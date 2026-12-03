"""Decision windows execute ordinary world ticks, stopping each row at its first terminal tick."""
from __future__ import annotations

import torch

from . import actions


def merge_active(state, new_state, entry, active):
    """Neither tracker state nor terminal records may advance for frozen rows."""
    merged = tuple(torch.where(active.reshape((-1,) + (1,) * (old.ndim - 1)), new, old)
                   for old, new in zip(state, new_state))
    return merged, (entry[0] & active, *entry[1:])


def track_active(tracker, prev, nxt, info, total, raw, active):
    old = tracker.state()
    state, entry = tracker.step(old, prev, nxt, info, total, raw)
    state, entry = merge_active(old, state, entry, active)
    tracker.load_state(state)
    return entry


def run_window(envw, obs, action, mode, *, gamma=1.0, timer=None, active=None,
               on_step=None, before_step=None, max_ticks=None, compact=False, batch_ticks=False):
    """Return final observation, first terminal code per row and discounted interval reward.

    A callback sees every world tick, with a mask identifying rows that actually
    advanced. New episodes after auto-reset wait until the next decision.
    Opting into compact allows callbacks to receive TickObs on interior ticks.
    The returned observation is always full, including for frozen rows.
    """
    # Only a trusted caller whose callback consumes the supplied snapshots
    # (and does not read or mutate the live env) opts into deferred callbacks.
    if (batch_ticks and compact and mode == "hold6" and active is None
            and before_step is None and max_ticks is None
            and getattr(envw, "supports_batched_hold6", False)):
        done = torch.zeros_like(action, dtype=torch.int64)
        reward = torch.zeros_like(action, dtype=torch.float32)
        for phase, (nxt, info, mask) in enumerate(envw.batched_hold6(action, timer)):
            if on_step is not None:
                total = on_step(obs, nxt, info, mask)
                reward = reward + gamma ** phase * torch.where(mask, total, 0)
            done = torch.where(mask, info.done, done)
            obs = nxt
        return obs, done, reward

    ticks = actions.decision_frames(mode)
    if max_ticks is not None:
        ticks = min(ticks, max_ticks)
    legacy = mode == "frame" and active is None
    if active is None:
        active = torch.ones_like(action, dtype=torch.bool)
    if legacy and ticks == 1:
        if before_step is not None:
            before_step(obs, active)
        nxt, info = envw.step(action, timer)
        reward = (on_step(obs, nxt, info, active) if on_step is not None else
                  torch.zeros_like(action, dtype=torch.float32))
        return nxt, info.done, reward
    done = torch.zeros_like(action, dtype=torch.int64)
    reward = torch.zeros_like(action, dtype=torch.float32)
    compact = compact and mode != "frame" and getattr(envw, "supports_compact_ticks", False)
    for phase in range(ticks):
        if before_step is not None:
            before_step(obs, active)
        request = actions.window_request(mode, action, phase)
        kwargs = {}
        if mode in actions.INTENT_MODES:
            kwargs = {"window_action": action, "window_phase": phase}
        if compact and phase + 1 < ticks:
            nxt, info = envw.step(request, timer, active=active, compact=True, **kwargs)
        else:
            nxt, info = envw.step(request, timer, active=active, **kwargs)
        if mode != "frame":
            info.window_action = action
            info.window_phase = torch.full_like(action, phase)
        if on_step is not None:
            total = on_step(obs, nxt, info, active)
            reward = reward + gamma ** phase * torch.where(active, total, 0)
        done = torch.where(active, info.done, done)
        active = active & (info.done == 0)
        obs = nxt
    return obs, done, reward
