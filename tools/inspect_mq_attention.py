#!/usr/bin/env python3
"""Observe MQ attention on scene JSON; CPU float32, no training or action feedback."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import numpy as np
import torch

from stgtrain.checkpoint import load_checkpoint
from stgtrain.config import from_dict
from stgtrain.envwrap import LASER_COLS, RawObs
from stgtrain.featurize.danger_topk_v8 import DangerTopKV8
from stgtrain.models.set_attn_mq import SetAttnMQ
from stgtrain.models.set_attn_mq_gru import SetAttnMQGRU

DIRECTIONS = ("stay", "up", "up-right", "right", "down-right", "down", "down-left", "left", "up-left")
ACTION_LABELS = [f"{d}{' slow' if slow else ''}" for d in DIRECTIONS for slow in (False, True)]


class ProbeFeaturizer(DangerTopKV8):
    """Capture the indices selected by the production path, without repeating Top-K."""

    def extra_bullet_features(self, obs, relative, idx, selected):
        self.selected_indices = idx.detach().clone()
        return super().extra_bullet_features(obs, relative, idx, selected)


def scene_observation(scene: dict, feat: ProbeFeaturizer) -> tuple[RawObs, list[str]]:
    if scene.get("version") != 1 or scene.get("mode") != "fixed_player":
        raise ValueError("expected scene version 1, mode fixed_player")
    frames, p = scene["frames"], scene["player"]
    if not frames or scene["fps"] <= 0:
        raise ValueError("scene must have frames and positive fps")
    if not 0 <= p["prev_action"] < 18 or p["hit_radius"] < 0 or p["speed"] < 0:
        raise ValueError("invalid player action, hit radius or speed")
    if any(f.get("lasers") or f.get("enemies") for f in frames):
        raise ValueError("this probe supports bullets only")
    ids = list(dict.fromkeys(b["id"] for f in frames for b in f["bullets"]))
    if any(not isinstance(i, str) or not i or i.startswith("@") for i in ids):
        raise ValueError("bullet IDs must be strings, nonempty, and must not start with @")
    index = {bid: i for i, bid in enumerate(ids)}
    n, cap = len(frames), max(feat.kb, len(ids))
    bullets, mask = torch.zeros(n, cap, 5), torch.zeros(n, cap, dtype=torch.bool)
    for t, f in enumerate(frames):
        if len({b["id"] for b in f["bullets"]}) != len(f["bullets"]):
            raise ValueError(f"duplicate bullet ID at frame {f['frame']}")
        for b in f["bullets"]:
            if b["radius"] < 0:
                raise ValueError("bullet radius must be nonnegative")
            j = index[b["id"]]
            bullets[t, j] = torch.tensor([b[k] for k in ("x", "y", "vx", "vy", "radius")])
            mask[t, j] = True
    xy = torch.tensor([[p["x"], p["y"]]], dtype=torch.float32).repeat(n, 1)
    obs = RawObs(
        player_xy=xy, player_hit_r=torch.full((n,), float(p["hit_radius"])),
        player_speed=torch.full((n,), float(p["speed"])), player_focus=torch.full((n,), bool(p["focus"])),
        bullets=bullets, bullets_mask=mask, enemies=torch.zeros(n, feat.ke, 6),
        enemies_mask=torch.zeros(n, feat.ke, dtype=torch.bool), target_xy=xy.clone(),
        target_valid=torch.zeros(n, dtype=torch.bool),
        prev_action=torch.full((n,), int(p["prev_action"]), dtype=torch.long),
        dir_held=torch.full((n,), float(p["dir_held"])), slow_held=torch.full((n,), float(p["slow_held"])),
        lasers=torch.zeros(n, feat.kl, len(LASER_COLS)),
        lasers_mask=torch.zeros(n, feat.kl, dtype=torch.bool), laser_start_len=torch.zeros(n, feat.kl),
    )
    for value in vars(obs).values():
        if isinstance(value, torch.Tensor) and not torch.isfinite(value).all():
            raise ValueError("scene contains non-finite observations")
    return obs, ids


def attention(q, k, v, mask):
    bias = (~mask).to(q.dtype)[:, None, None, :] * -1e4
    weights = ((q @ k.transpose(-1, -2)) / q.shape[-1] ** .5 + bias).softmax(-1)
    weighted_v = (weights @ v).transpose(1, 2).flatten(2)
    # The production all-empty softmax is uniform, but carries no valid entity evidence.
    displayed = weights * mask[:, None, None, :]
    return displayed, weighted_v


class AttentionCapture:
    """Read-only hooks; Q/K/V and the SDPA result come from the real forward call."""

    def __init__(self, model):
        self.handles, self.raw, self.data, self.errors = [], {}, {}, {}
        for name, module in model.named_modules():
            if name.startswith("joint_sa.") or name.startswith("readout.sa."):
                if hasattr(module, "qkv"):
                    self.save_hook(module.qkv, name + ".qkv", raw=True)
                    self.input_hook(module.proj, name + ".weighted_v")
                    self.handles.append(module.register_forward_hook(self.self_hook(name)))
        self.save_hook(model.readout.q, "readout.q", raw=True)
        self.save_hook(model.readout.kv, "readout.kv", raw=True)
        self.input_hook(model.readout.proj, "readout.weighted_v")
        self.handles.append(model.readout.register_forward_hook(self.readout_hook))
        for name in ("trunk", "dens_proj", "ctx"):
            self.save_hook(getattr(model, name), name)

    def save_hook(self, module, name, raw=False):
        def save(_module, _args, output):
            (self.raw if raw else self.data)[name] = output.detach().clone()
        self.handles.append(module.register_forward_hook(save))

    def input_hook(self, module, name):
        def save(_module, args):
            self.raw[name] = args[0].detach().clone()
        self.handles.append(module.register_forward_pre_hook(save))

    def check(self, name, reconstructed):
        actual = self.raw[name + ".weighted_v"]
        self.errors[name] = float((actual - reconstructed).abs().max())
        torch.testing.assert_close(reconstructed, actual, atol=2e-5, rtol=2e-5)

    def self_hook(self, name):
        def save(module, args, output):
            x, mask = args
            n, k, d = x.shape
            q, kk, v = self.raw[name + ".qkv"].view(n, k, 3, module.heads, module.dk).permute(2, 0, 3, 1, 4)
            weights, weighted_v = attention(q, kk, v, mask)
            self.check(name, weighted_v)
            self.data[name + ".attention"] = weights * mask[:, None, :, None]
            self.data[name + ".activation"] = output.detach().clone() * mask[..., None]
        return save

    def readout_hook(self, module, args, output):
        tokens, mask, _ctx = args
        n, k, d = tokens.shape
        q = self.raw["readout.q"].view(n, -1, module.heads, module.dk).transpose(1, 2)
        kk, v = self.raw["readout.kv"].view(n, k, 2, module.heads, module.dk).permute(2, 0, 3, 1, 4)
        if module.null_key is not None:
            kk = torch.cat((kk, module.null_key.to(kk.dtype)[None, :, None, :].expand(n, -1, -1, -1)), dim=2)
            v = torch.cat((v, v.new_zeros(n, module.heads, 1, module.dk)), dim=2)
            self.data["joint_token_mask"] = mask.detach().clone()
            mask = torch.cat((mask, mask.new_ones(n, 1)), dim=1)
        weights, weighted_v = attention(q, kk, v, mask)
        self.check("readout", weighted_v)
        self.data.update({"readout.attention": weights, "readout.activation": output.detach().clone(),
                          "joint_tokens": tokens.detach().clone(), "token_mask": mask.detach().clone()})

    def close(self):
        for handle in self.handles:
            handle.remove()


@torch.inference_mode()
def inspect_scene(model, feat, scene):
    model.eval()
    obs, ids = scene_observation(scene, feat)
    feats = feat(obs)
    recurrent = isinstance(model, SetAttnMQGRU)

    def forward():
        if recurrent:
            # Each scene row is one policy decision, in chronological order.
            sequence = {k: v[:, None] for k, v in feats.items()}
            starts = torch.zeros(len(scene["frames"]), 1, dtype=torch.bool)
            starts[0] = True
            logits, values, state = model.forward_sequence(sequence, model.initial_state(1, "cpu"), starts)
            return logits[:, 0], values[:, 0], state
        return model(feats)

    expected = forward()
    capture = AttentionCapture(model)
    try:
        actual = forward()
        logits, values = actual[:2]
        for a, b in zip(expected, actual):
            torch.testing.assert_close(a, b, rtol=0, atol=0)
    finally:
        capture.close()
    data = {k: v.cpu().numpy() for k, v in capture.data.items()}
    idx = feat.selected_indices.numpy()
    selected_ids = np.full(idx.shape, "", dtype=f"<U{max([len(i) for i in ids] + [1])}")
    for t, j in zip(*np.where(feats["bullets_mask"].numpy())):
        selected_ids[t, j] = ids[idx[t, j]]
    token_ids = np.full(data["token_mask"].shape, "", dtype=f"<U{max([len(i) for i in ids] + [7])}")
    token_ids[:, :feat.kb] = selected_ids
    has_null = model.readout.null_key is not None
    if model.player_token_enabled:
        token_ids[:, -2 if has_null else -1] = "@player"
    if has_null:
        token_ids[:, -1] = "@null"
    data.update({"logits": logits.numpy(), "probabilities": logits.softmax(-1).numpy(),
                 "values": values.numpy(), "selected_indices": idx, "token_ids": token_ids,
                 "density": feats["density"].numpy(), "bullets": obs.bullets.numpy(),
                 "bullets_mask": obs.bullets_mask.numpy(), "bullet_ids": np.array(ids, dtype=str),
                 "frames": np.array([f["frame"] for f in scene["frames"]]),
                 "action_labels": np.array(ACTION_LABELS)})
    checks = {"hook_output_max_abs_error": 0.0, "attention_reconstruction_max_abs_errors": capture.errors}
    if recurrent:
        checks["recurrent_state"] = "zero initial h; carry h chronologically; one decision per scene frame (not game control cadence)"
    return data, checks


def render(scene, data, out: Path, *, head=0, query=0, stride=3, show=False):
    import matplotlib
    if not show:
        matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.animation import FuncAnimation, PillowWriter
    from matplotlib.colors import Normalize
    from matplotlib.patches import Circle

    weights = data["readout.attention"]
    n, heads, queries, _ = weights.shape
    if not 0 <= head < heads or not 0 <= query < queries:
        raise ValueError(f"head must be 0..{heads-1}, query 0..{queries-1}")
    frames, p = data["frames"], scene["player"]
    labels = list(data["bullet_ids"])
    for label in ("@player", "@null"):
        if label in data["token_ids"]:
            labels.append(label)
    # Align per-slot attention back to stable IDs before drawing temporal curves.
    aligned = np.zeros((n, heads, queries, len(labels)))
    for j, label in enumerate(labels):
        aligned[..., j] = (weights * (data["token_ids"] == label)[:, None, None, :]).sum(-1)
    if labels:
        dense = len(labels) > 8
        fig, axes = plt.subplots(queries, heads, figsize=(3.1 * heads, 2.1 * queries), squeeze=False,
                                 sharex=True, sharey=True, layout="constrained")
        maximum = max(float(aligned.max()), 1e-6)
        for q in range(queries):
            for h in range(heads):
                ax = axes[q, h]
                if dense:
                    im = ax.imshow(aligned[:, h, q].T, origin="lower", aspect="auto",
                                   extent=(frames[0] - .5, frames[-1] + .5, -.5, len(labels) - .5),
                                   vmin=0, vmax=maximum, cmap="viridis", interpolation="nearest")
                    ticks = np.linspace(0, len(labels) - 1, 5, dtype=int)
                    ax.set(yticks=ticks, yticklabels=[labels[i] for i in ticks], ylabel="entity ID")
                    ax.tick_params(axis="y", labelsize=7)
                else:
                    for j, label in enumerate(labels):
                        ax.plot(frames, aligned[:, h, q, j], label=label)
                    ax.set(ylim=(-.03, 1.03), ylabel="attention")
                ax.set(title=f"Q{q} / H{h}", xlabel="frame")
        if dense:
            fig.colorbar(im, ax=axes.ravel().tolist(), label="Attention (shared scale across all frames/heads)", shrink=.7)
        else:
            axes[0, 0].legend(fontsize=8)
        fig.suptitle(f"{scene['name']} | readout attention by stable entity ID")
        fig.savefig(out / "all_heads.png", dpi=120)
        plt.close(fig)

    fig = plt.figure(figsize=(14, 8), layout="constrained")
    grid = fig.add_gridspec(2, 3, width_ratios=(1, 1.2, 1.2))
    world = fig.add_subplot(grid[:, 0])
    att = fig.add_subplot(grid[0, 1])
    act = fig.add_subplot(grid[0, 2])
    probability = fig.add_subplot(grid[1, 1])
    timeline = fig.add_subplot(grid[1, 2])
    cmap, norm = plt.get_cmap("viridis"), Normalize(0, 1)
    world.set(xlim=(-192, 192), ylim=(448, 0), aspect="equal", xlabel="x (px)", ylabel="y (px)")
    world.add_patch(Circle((p["x"], p["y"]), p["hit_radius"], color="black"))
    world.scatter([p["x"]], [p["y"]], marker="+", c="black", s=100)
    circles, texts = [], []
    for bid in data["bullet_ids"]:
        circle = Circle((0, 0), 4, edgecolor="black")
        world.add_patch(circle)
        circles.append(circle)
        texts.append(world.text(0, 0, str(bid), fontsize=8))
    fig.colorbar(plt.cm.ScalarMappable(norm=norm, cmap=cmap), ax=world, label="Readout attention (0..1)", shrink=.5)
    display_labels = labels or ["no valid keys"]
    att_img = att.imshow(np.zeros((queries, len(display_labels))), vmin=0, vmax=1, aspect="auto", cmap=cmap)
    att.set(xticks=range(len(display_labels)), xticklabels=display_labels,
            yticks=range(queries), yticklabels=[f"Q{q}" for q in range(queries)], title=f"All queries / H{head}")
    if len(labels) > 8:
        ticks = np.linspace(0, len(labels) - 1, 5, dtype=int)
        att.set(xticks=ticks, xticklabels=[labels[i] for i in ticks])
        att.tick_params(axis="x", labelsize=7)
    activation = data["readout.activation"]
    limit = max(float(np.abs(activation).max()), 1e-6)
    act_img = act.imshow(activation[0], aspect="auto", cmap="RdBu_r", vmin=-limit, vmax=limit)
    act.set(title="Query activation after exchange", xlabel="channel", ylabel="query")
    fig.colorbar(act_img, ax=act, shrink=.7)
    bars = probability.barh(range(18), data["probabilities"][0], color="#397a94")
    probability.set(yticks=range(18), yticklabels=ACTION_LABELS, xlim=(0, 1), xlabel="probability",
                    title="Requested actions (no motion feedback)")
    probability.tick_params(axis="y", labelsize=7)
    for q in range(queries):
        timeline.plot(frames, np.linalg.norm(activation[:, q], axis=-1), label=f"Q{q}")
    timeline.set(title="Query activation norm", xlabel="frame", ylabel="L2 norm")
    timeline.legend(fontsize=8)
    cursor = timeline.axvline(frames[0], color="black", alpha=.4)
    title = fig.suptitle("")

    def update(t):
        title.set_text(f"{scene['name']} | frame {frames[t]} | Q{query} / H{head} | value {data['values'][t]:.3f}")
        for j, (circle, text) in enumerate(zip(circles, texts)):
            valid = bool(data["bullets_mask"][t, j])
            circle.set_visible(valid)
            text.set_visible(valid and len(labels) <= 8)
            if valid:
                x, y, _vx, _vy, radius = data["bullets"][t, j]
                circle.center = (x, y)
                circle.set_radius(radius)
                circle.set_facecolor(cmap(norm(aligned[t, head, query, j])))
                text.set_position((x + radius + 4, y))
        att_img.set_data(aligned[t, head] if labels else np.zeros((queries, 1)))
        act_img.set_data(activation[t])
        for bar, value in zip(bars, data["probabilities"][t]):
            bar.set_width(value)
        cursor.set_xdata([frames[t], frames[t]])
        valid_count = int(data["token_mask"][t].sum())
        world.set_title(f"Fixed player | {valid_count} valid keys\nSingle key: attention = 1 by construction" if valid_count == 1
                        else f"Fixed player | {valid_count} valid keys")

    update(n - 1)
    fig.savefig(out / "snapshot.png", dpi=140)
    sample = list(range(0, n, stride))
    if sample[-1] != n - 1:
        sample.append(n - 1)
    animation = FuncAnimation(fig, update, frames=sample, interval=1000 * stride / scene["fps"], blit=False)
    animation.save(out / "probe.gif", writer=PillowWriter(fps=scene["fps"] / stride), dpi=90)
    if show:
        plt.show()
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("scene", type=Path)
    ap.add_argument("checkpoint", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--head", type=int, default=0, help="zero-based head shown in scene overlay")
    ap.add_argument("--query", type=int, default=0, help="zero-based query shown in scene overlay")
    ap.add_argument("--stride", type=int, default=3, help="render every Nth frame; inference retains every frame")
    ap.add_argument("--show", action="store_true")
    a = ap.parse_args()
    if a.stride < 1:
        ap.error("--stride must be positive")
    torch.set_num_threads(2)
    scene = json.loads(a.scene.read_text())
    ck = load_checkpoint(a.checkpoint)
    cfg = from_dict(ck["cfg"])
    models = {"set_attn_mq": SetAttnMQ, "set_attn_mq_gru": SetAttnMQGRU}
    if cfg["model"]["name"] not in models or cfg["featurize"]["name"] != "danger_topk_v8":
        ap.error("this probe requires set_attn_mq or set_attn_mq_gru / danger_topk_v8")
    feat = ProbeFeaturizer(cfg)
    model = models[cfg["model"]["name"]](cfg, feat.spec())
    if model.actor.out_features != len(ACTION_LABELS):
        ap.error("this probe supports the 18-action policy only")
    state = ck["state"]["agent"]
    model.load_state_dict({k.removeprefix("model."): v for k, v in state.items()}, strict=True)
    data, checks = inspect_scene(model, feat, scene)
    a.out.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(a.out / "activations.npz", **data)
    report = {"scene": str(a.scene.resolve()), "checkpoint": str(a.checkpoint.resolve()),
              "update": int(ck["update"]), "model": cfg["model"], "featurize": cfg["featurize"],
              "precision": "CPU float32", "mode": "fixed player; target follows player; no motor or collision simulation",
              "frames": len(scene["frames"]), "checks": checks,
              "array_shapes": {k: list(v.shape) for k, v in data.items()},
              "notes": ["Attention is a relative reading weight, not causal importance or danger.",
                        "Padded keys and query rows are zeroed in displayed attention; @null is a valid zero-V readout key when enabled.",
                        "Policy outputs are requested actions; they do not move the player."]}
    (a.out / "report.json").write_text(json.dumps(report, indent=2) + "\n")
    render(scene, data, a.out, head=a.head, query=a.query, stride=a.stride, show=a.show)
    print(json.dumps({"out": str(a.out), "checks": checks}, indent=2))


if __name__ == "__main__":
    main()
