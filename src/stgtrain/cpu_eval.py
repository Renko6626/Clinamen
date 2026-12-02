"""CPU evaluation workers. Each process reuses its inference model across card/rank batches."""
from concurrent.futures import ProcessPoolExecutor
from copy import deepcopy
from multiprocessing import get_context
from types import SimpleNamespace

import torch

from .cards import compile_cards
from .registry import load_builtins


def _initialize(cfg, model, featurizer, cards, hysteresis):
    global _cfg, _policy, _featurizer, _cards, _hysteresis, _images
    load_builtins()
    torch.set_num_threads(cfg["eval"]["torch_threads"] or 1)
    cfg["env"]["threads"] = cfg["eval"]["env_threads"] or 1
    _cfg, _featurizer, _cards, _hysteresis = cfg, featurizer, cards, hysteresis
    _images = {}
    _policy = SimpleNamespace(agent_inference=SimpleNamespace(model=model))


def _run_batch(batch):
    from .evaluate import _run_groups

    _, items = batch
    # Keep images only for the current batch; neighboring ranks can reuse a compiled card.
    global _images
    card_ids = {sp.card for sp, _ in items}
    _images = {cid: _images[cid] for cid in card_ids if cid in _images}
    missing = {cid: _cards[cid] for cid in card_ids if cid not in _images}
    if missing:
        _images.update(compile_cards(missing, shot_profile=_cfg["env"]["shot_profile"]))
    groups = [(_images[sp.card], sp.card, rank) for sp, rank in items]
    with torch.inference_mode():
        return _run_groups(_cfg, _policy, _featurizer, groups, items[0][0].episodes, torch.device("cpu"), _hysteresis)


def cpu_batch_results(cfg, model, featurizer, cards, hysteresis, batches):
    # spawn is safe when the parent has already initialized CUDA and native thread pools.
    snapshot = deepcopy(model).cpu().eval().requires_grad_(False)
    workers = min(cfg["eval"]["cpu_workers"], len(batches))
    selected = {sp.card: cards[sp.card] for _, batch in batches for sp, _ in batch}
    with ProcessPoolExecutor(max_workers=workers, mp_context=get_context("spawn"),
                             initializer=_initialize, initargs=(cfg, snapshot, featurizer, selected, hysteresis)) as pool:
        yield from pool.map(_run_batch, batches, chunksize=1)
