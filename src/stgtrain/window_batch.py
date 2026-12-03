"""Hold6 survival-prefix transport and state commit.

No world-dependent motor input is needed before a row's first terminal tick.
Predict the buttons assuming survival, let native stepping determine the real
prefix, then replay only those state transitions, including terminal resets.
"""
from __future__ import annotations

import torch

from . import actions
from .envwrap import DIR_HOLD_NEVER, StepInfo, TickObs, _SmallObsSlab, _SMALL_KEYS, _phase
from .perf import maybe_record
from .rollout_graph import FastCudaGraph

TICKS = 6


class Hold6Batch:
    def __init__(self, envw):
        w = self.w = envw
        self.pre_graph = FastCudaGraph(self._predict, warmup=3, clone_outputs=False)
        self.post_graph = FastCudaGraph(self._commit, warmup=3)
        self.pre_fn = w._get_pre_graph().module
        self.post_fn = w._get_post_graph(with_tick=True).module
        self.small = w._small_slab or _SmallObsSlab(dict(w.buf), w.n, pin=False)
        self.small_size = self.small.slab.numel()
        self.slot_size = (self.small_size + w.n + 3) // 4 * 4
        self.host = torch.empty((TICKS, self.slot_size), dtype=torch.uint8,
                                pin_memory=w.device.type == "cuda")
        # Shared by the two graphs on the same stream. The blocking button D2H
        # fences the previous post graph + upload before host slots are reused;
        # this window's upload/replay is ordered after its prediction replay.
        self.device_slots = torch.empty(self.host.shape, dtype=torch.uint8, device=w.device)
        self.predicted = torch.empty((TICKS, 13, w.n), dtype=torch.int64, device=w.device)
        self.host_buttons = torch.empty((TICKS, w.n), dtype=torch.int32,
                                        pin_memory=w.device.type == "cuda")
        self.active = torch.ones(w.n, dtype=torch.bool)
        self.active_dev = torch.ones(w.n, dtype=torch.bool, device=w.device)
        self.idle_buttons = int(w._buttons[0])

    def _state(self):
        w = self.w
        return (w.prev_action, w.dir_hold, w.slow_held, w.prev_request_buttons,
                w.request_dir_hold, w.request_shift_hold if w.track_quick_shift else w.request_dir_hold,
                *w.motor.dir_state, *w.motor.slow_state, w.motor.age, w.prev_buttons,
                w.mirrored, w.intent.mode, w.intent.target, w.intent.countdown)

    def _predict(self, want, active, state):
        (act, dh, sh, req, rh, rsh, dn, dp, dw, sn, sp, sw, age, btn,
         mirror, _, _, _) = state
        for phase in range(TICKS):
            pre = self.pre_fn(want, active, mirror, act, dh, sh, req, rh, rsh,
                              dn, dp, dw, sn, sp, sw, age)
            torch.stack([pre[i] for i in (0, 2, 3, *range(7, 17))], out=self.predicted[phase])
            (act, _, buttons, req, _, _, _, rh, rsh, sh,
             dn, dp, dw, sn, sp, sw, age) = pre
            dh = torch.where(actions.direction_changed(btn, buttons), torch.zeros_like(dh), dh + 1)
            btn = buttons
        return self.predicted[:, 1].to(torch.int32).contiguous()

    def _commit(self, want, state, samples):
        w = self.w
        records = []
        for phase in range(TICKS):
            (act, dh, sh, req, rh, rsh, dn, dp, dw, sn, sp, sw, age, btn,
             mirror, mode, target, cd) = state
            raw = self.small.views(self.device_slots[phase, :self.small_size], compact=True)
            active = self.device_slots[phase, self.small_size:self.small_size+w.n].view(torch.bool)
            (pa, pb, pr, ph, psh, msh, pdn, pdp, pdw, psn, psp, psw, page) = self.predicted[phase].unbind()

            # Surviving rows use precisely the precomputed motor transition.
            # Frozen rows may now have a new mirror/intent and reset motor state;
            # their StepInfo snapshots still follow the old masked-tick semantics.
            executed = torch.where(active, pa.to(want.dtype), act.to(want.dtype))
            buttons = torch.where(active, pb, self.idle_buttons)
            req_ids = torch.where(mirror, w._mirror[want], want)
            requests = torch.where(active, pr, w._requested_buttons[req_ids])
            req_hold = (rh + 1).clamp_max(DIR_HOLD_NEVER)
            req_shift = torch.where(active, rsh, DIR_HOLD_NEVER) if w.track_quick_shift else None
            rh, rsh, sh, dn, dp, dw, sn, sp, sw, age = (
                torch.where(active, new, old) for new, old in zip(
                    (ph, psh, msh, pdn, pdp, pdw, psn, psp, psw, page),
                    (rh, rsh, sh, dn, dp, dw, sn, sp, sw, age)))

            post = self.post_fn(raw["done"], raw["events"], raw["ep_frames"], raw["start_index"],
                               raw["player"], active, buttons, requests, req_hold, executed,
                               *(s[phase] for s in samples), btn, dh, sh, act, req, rh, rsh, mirror,
                               mode, target, cd, dn, dp, dw, sn, sp, sw)
            (done, events, frames, start, refreshed, prev_btn, hold, mode_snap,
             player, hit_r, target_out, nreq, nrh, nrsh, nbtn, ndh, nsh, nact,
             nmirror, sign, nmode, ntarget, ncd, ndn, ndp, ndw, nsn, nsp, nsw) = post
            records.append((player, hit_r, target_out, raw["near_edge"], active,
                            done, events, frames, start, refreshed, prev_btn, hold,
                            mode_snap, buttons, requests, req, req_hold, req_shift,
                            executed, executed != want))
            state = (nact, ndh, nsh, nreq, nrh, nrsh, ndn, ndp, ndw, nsn, nsp, nsw,
                     age, nbtn, nmirror, nmode, ntarget, ncd)
        # Pack once across ticks: FastCudaGraph otherwise clones each of
        # roughly 120 independent snapshots on every replay.
        packed = tuple(torch.stack(values) if values[0] is not None else None
                       for values in zip(*records))
        return state, sign, packed

    def _load_state(self, state, sign):
        w = self.w
        (w.prev_action, w.dir_hold, w.slow_held, w.prev_request_buttons,
         w.request_dir_hold, rsh, dn, dp, dw, sn, sp, sw, w.motor.age,
         w.prev_buttons, w.mirrored, w.intent.mode, w.intent.target, w.intent.countdown) = state
        w._mirror_sign = sign
        if w.track_quick_shift:
            w.request_shift_hold = rsh
        w.motor.dir_state = [dn, dp, dw]
        w.motor.slow_state = [sn, sp, sw]
        w.motor.t += TICKS

    def _snapshot(self, phase):
        w = self.w
        slot = self.host[phase]
        if w._small_slab is not None:
            slot[:self.small_size].copy_(self.small.slab)
        else:
            views = self.small.views(slot[:self.small_size], compact=True)
            for k in _SMALL_KEYS:
                views[k].copy_(w.buf[k])
            if phase + 1 < TICKS:
                views["near_edge"].copy_(w._near_edge)
            else:
                views["near_edge"].fill_(float("inf"))
        slot[self.small_size:self.small_size+w.n].view(torch.bool).copy_(self.active)

    def run(self, want, timer):
        w = self.w
        state = self._state()
        with _phase(timer, "env_step"):
            with _phase(timer, "pre_window_graph"):
                buttons = self.pre_graph(want, self.active_dev, state)
            with _phase(timer, "env_step_d2h"):
                # Blocking D2H also fences the preceding window's pinned uploads.
                self.host_buttons.copy_(buttons)
            self.active.fill_(True)
            if w._near_edge is None:
                w._near_edge = torch.empty(w.n, dtype=torch.float32)
            for phase in range(TICKS):
                summary = phase + 1 < TICKS
                cpu_buttons = self.host_buttons[phase]
                # Native sees exactly the frozen action used by the old loop.
                cpu_buttons.masked_fill_(~self.active, self.idle_buttons)
                native_buttons = cpu_buttons.view(torch.uint32)
                with _phase(timer, "env_step_summary" if summary else "env_step_full"):
                    if summary:
                        w.env.step_masked_summary(native_buttons, self.active, w._near_edge,
                                                  fused_norm=w.device.type == "cpu")
                    else:
                        w.env.step_masked(native_buttons, self.active)
                self._snapshot(phase)
                ended = w.buf["done"][:w.n] != 0
                # Must install hit radius immediately after the actual terminal,
                # before the subsequent native call, exactly as in EnvWrapper.step.
                if w.hit_extra is not None:
                    w._draw_hit(ended)
                self.active.logical_and_(~ended)
                if summary and timer is not None:
                    dropped = w.buf["bullets_dropped"]
                    counts = w.buf["bullets_total"] - dropped
                    maybe_record(timer, "bullet_rows", int(counts.sum()))
                    maybe_record(timer, "bullets_env_max", int(counts.max()))
                    maybe_record(timer, "bullets_dropped", int(dropped.sum()))
                    maybe_record(timer, "bullets_drop_envs", int((dropped > 0).sum()))
        with _phase(timer, "h2d"):
            with _phase(timer, "h2d_copy"):
                self.device_slots.copy_(self.host, non_blocking=w.device.type == "cuda")
                maybe_record(timer, "h2d_bytes", self.host.numel())
                maybe_record(timer, "h2d_copies", 1)
                boundary = self.small.views(self.device_slots[-1, :self.small_size], compact=False)
                raw = w._copy_in(timer, raw_small=boundary)
            with _phase(timer, "h2d_state"):
                samples = []
                # Preserve order of generation and block refills (mode RNG shares
                # its generator with target RNG); no mask-dependent RNG draws here.
                for _ in range(TICKS):
                    samples.append((w._next_mirror_flips(), w.intent._sample_modes(),
                                    *w.intent._sample(), *w.intent._sample()))
                with _phase(timer, "post_window_graph"):
                    state, sign, records = self.post_graph(want, state, tuple(torch.stack(s) for s in zip(*samples)))
                self._load_state(state, sign)
            out = []
            for phase in range(TICKS):
                record = (field[phase] if field is not None else None for field in records)
                (player, hit, target, near, active, done, events, frames, start, refreshed,
                 prev_btn, hold, mode, buttons, req, prev_req, req_hold, req_shift,
                 executed, overridden) = record
                info = StepInfo(done=done, events=events, ep_frames=frames, refreshed=refreshed,
                                buttons=buttons, prev_buttons=prev_btn, dir_hold=hold,
                                overridden=overridden, start_index=start, intent_mode=mode,
                                request_buttons=req, prev_request_buttons=prev_req,
                                request_dir_hold=req_hold, window_action=want,
                                window_phase=torch.full_like(want, phase), executed_action=executed,
                                request_shift_hold=req_shift)
                obs = (TickObs(player, hit, target, near) if phase + 1 < TICKS
                       else w._decode(raw, timer, active=active))
                out.append((obs, info, active))
        return out
