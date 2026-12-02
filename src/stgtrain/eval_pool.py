"""Greedy evaluation with a persistent simulation slot per active episode."""
from __future__ import annotations

from collections import Counter
from time import perf_counter

import stg_rl
import torch

from .actions import TAP_MODES
from .decision import run_window, track_active
from .envwrap import EnvWrapper
from .episodes import EpisodeTracker
from .evaluate import InferencePolicy, _select_obs, evaluation_precision
from .reward import RewardFn


@torch.inference_mode()
def pool_records(cfg, ppo, featurizer, images, specs, device, hysteresis, card_sources):
    mode = cfg.get("control", {}).get("mode", "frame")
    if mode in TAP_MODES and hysteresis > 0:
        raise ValueError(f"{mode} does not support action hysteresis")
    if (not cfg['eval']['greedy'] or not cfg['eval']['batched'] or cfg['intent']['name'] != 'follow_player_v1'
            or cfg['env']['warmup_max'] != 0):
        raise ValueError('eval.pool_size requires batched greedy evaluation, follow_player_v1 and warmup_max=0')
    if not hasattr(stg_rl.VecEnv, 'reset_eval_slots'):
        raise RuntimeError('eval.pool_size requires stg_rl >= 0.4.13')

    groups = [(spec.card, rank, spec.episodes) for spec in specs for rank in spec.ranks]
    if not groups:
        return {}
    bucket_counts = Counter()
    start_ids = []
    records = {}
    for card, rank, episodes in groups:
        records[card, rank] = [None] * episodes
        start_ids.append(bucket_counts[episodes])
        bucket_counts[episodes] += 1

    order = list(range(len(groups)))
    if card_sources is not None:
        # Start long cards early so they can run concurrently with the rest of the suite.
        order.sort(key=lambda g: -card_sources[groups[g][0]].meta.get('time_limit', 0))
    tasks = [(g, replica) for g in order for replica in range(groups[g][2])]
    width = min(cfg['eval']['pool_size'], len(tasks))
    group_starts = [stg_rl.Start(card, 0, rank) for card, rank, _ in groups]
    env = EnvWrapper(cfg, {card: images[card] for card, _, _ in groups}, group_starts, device,
                     seed=cfg['eval']['seed'], num_envs=width, mirror=False, eval_pool=True,
                     eval_replicas=max(spec.episodes for spec in specs))
    reward = RewardFn(cfg)
    tracker = EpisodeTracker(width, device, list(reward.terms), cfg['reward']['hold_radius'],
                             cfg['reward']['edge_margin'], env.frame_skip, cfg['intent']['interval'][1],
                             control_mode=mode)
    policy = InferencePolicy(ppo, width, device, evaluation_precision(cfg, device))
    slot_tasks = tasks[:width]
    policy_slots = list(range(width))
    selection = None
    obs = env.reset_eval_slots(policy_slots, [g for g, _ in slot_tasks], [r for _, r in slot_tasks])
    next_task = width
    completed = frames = steps = 0
    started = last_report = perf_counter()
    while completed < len(tasks):
        policy_obs = obs if selection is None else _select_obs(obs, selection)
        action = policy.act(featurizer(policy_obs), True, policy_obs.prev_action, hysteresis)
        if selection is not None:
            action = torch.zeros_like(obs.prev_action).index_copy_(0, selection, action)
        finished = []
        rows = []

        def on_step(prev, nxt, info, mask):
            total, raw = reward(prev, nxt, info)
            if mode == "frame":
                state, entry = tracker.step(tracker.state(), prev, nxt, info, total, raw)
                tracker.load_state(state)
            else:
                entry = track_active(tracker, prev, nxt, info, total, raw, mask)
            terminal = env.buf['done'].numpy().nonzero()[0].tolist()
            finished.extend(terminal)
            if terminal:
                rows.extend(tracker.finished_slots(entry, terminal))
            return total

        active = (None if mode == "frame" else
                  torch.tensor([g >= 0 for g, _ in slot_tasks], device=device))
        obs, done, _ = run_window(env, obs, action, mode, active=active, on_step=on_step,
                                 compact=getattr(reward, "supports_compact_ticks", False))
        steps += 1
        if finished:
            policy.reset_done(done if selection is None else done.index_select(0, selection))
            for row in rows:
                slot = row['env']
                group, replica = slot_tasks[slot]
                card, rank, _ = groups[group]
                row['env'], row['start'] = replica, start_ids[group]
                records[card, rank][replica] = row
                frames += row['frames']

            completed += len(finished)
            if completed == len(tasks):
                break
            new_tasks = tasks[next_task:next_task + len(finished)]
            next_task += len(new_tasks)
            assignments = new_tasks + [(-1, 0)] * (len(finished) - len(new_tasks))
            for slot, task in zip(finished, assignments):
                slot_tasks[slot] = task
            obs = env.reset_eval_slots(finished, [g for g, _ in assignments], [r for _, r in assignments])
            # During the final drain, shrink batch and GRU state together without changing logical IDs.
            if (len(tasks) - completed) * 4 <= len(policy_slots) * 3:
                keep = [i for i, slot in enumerate(policy_slots) if slot_tasks[slot][0] >= 0]
                if policy.state is not None:
                    policy.state = policy.state.index_select(0, torch.tensor(keep, device=device))
                policy_slots = [policy_slots[i] for i in keep]
                selection = torch.tensor(policy_slots, device=device)

        if cfg['eval'].get('log_progress') and steps % 64 == 0:
            now = perf_counter()
            if now - last_report >= 60:
                print(f'[eval] Pool {completed}/{len(tasks)} episodes | {min(width, len(tasks)-completed)} active | '
                      f'{frames/(now-started):.0f} completed-episode frames/s | Elapsed {now-started:.0f}s', flush=True)
                last_report = now
    return records
