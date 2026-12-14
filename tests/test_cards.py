import pytest
import stg_rl

from conftest import FIXTURES
from stgtrain.cards import EvalSpec, allowed_ranks, compile_cards, discover, load_splits, train_starts


def test_discover_finds_fixture_cards():
    cards = discover(FIXTURES / "cards")
    assert list(cards) == ["example_calm", "example_ring"]
    assert cards["example_calm"].meta["ranks"] == [0, 2]
    assert cards["example_ring"].meta == {}


def test_discover_missing_dir_is_empty(tmp_path):
    assert discover(tmp_path / "nope") == {}


def test_load_splits():
    specs = load_splits(FIXTURES / "eval_splits.toml", default_episodes=32)
    assert specs == [EvalSpec(card="example_calm", ranks=(2,), episodes=4)]
    assert load_splits(FIXTURES / "missing.toml", 32) == []


def test_allowed_ranks_filters_by_meta():
    cards = discover(FIXTURES / "cards")
    assert allowed_ranks(cards["example_calm"], [0, 1, 2, 3, 4]) == [0, 1, 2]
    assert allowed_ranks(cards["example_ring"], [1, 4]) == [1, 4]


def test_train_starts_excludes_eval_cards():
    cards = discover(FIXTURES / "cards")
    starts = train_starts(cards, {"example_calm"}, [2, 3])
    assert [(s.image, s.mark, s.rank) for s in starts] == [("example_ring", 0, 2), ("example_ring", 0, 3)]
    with pytest.raises(ValueError, match="起点"):
        train_starts(cards, {"example_calm", "example_ring"}, [2])


def test_compile_cards():
    images = compile_cards(discover(FIXTURES / "cards"))
    assert set(images) == {"example_calm", "example_ring"}
    assert all(isinstance(i, stg_rl.Image) for i in images.values())


def test_training_ranks_clamps_instead_of_dropping():
    from stgtrain.cards import training_ranks
    cards = discover(FIXTURES / "cards")
    calm = cards["example_calm"]                       # meta ranks = [0, 2]
    assert allowed_ranks(calm, [3, 4]) == []           # 严格过滤：这张卡没有 3/4 档
    assert training_ranks(calm, [3, 4]) == [2]         # 训练：钳到它最高的一档，不丢卡
    assert training_ranks(calm, [1]) == [1]            # 区间内原样
    assert training_ranks(calm, [0, 1, 2, 3]) == [0, 1, 2]   # 3 钳成 2 后与已有的 2 去重


def test_explicit_multi_roots_and_data_kind(tmp_path):
    from stgtrain.cards import Card
    original, synthetic = tmp_path / 'original', tmp_path / 'synthetic'
    for root, name, meta in [(original, 'base', 'source="th06"'), (synthetic, 'variant', 'source="synthetic"\ndata_kind="synthetic"\nbase_card="base"')]:
        d = root / name
        d.mkdir(parents=True)
        (d / 'main.ecl').write_text('sub main() {}')
        (d / 'meta.toml').write_text(meta)
    cards = discover([original, synthetic])
    assert cards['base'].data_kind == 'original'
    assert cards['variant'].data_kind == 'synthetic'
    assert Card('unknown', tmp_path, {'source': 'example'}).data_kind == 'unknown'
    assert Card('unknown', tmp_path, {}).data_kind == 'unknown'
    with pytest.raises(ValueError, match='起点'):
        train_starts(cards, {'base'}, [2])


def test_multi_roots_reject_duplicate_ids(tmp_path):
    for root in [tmp_path / 'a', tmp_path / 'b']:
        d = root / 'same'
        d.mkdir(parents=True)
        (d / 'main.ecl').write_text('sub main() {}')
    with pytest.raises(ValueError, match='重复'):
        discover([tmp_path / 'a', tmp_path / 'b'])


def test_card_manifest_maps_sources_without_changing_starts():
    from stgtrain.cards import Card, card_manifest
    cards = {'base': Card('base', FIXTURES, {'source': 'th06'}),
             'variant': Card('variant', FIXTURES, {'source': 'synthetic', 'base_card': 'base', 'mutation_id': 'rail'})}
    assert card_manifest(cards) == {'base': {'data_kind': 'original', 'source': 'th06', 'base_card': None, 'mutation_id': None},
                                    'variant': {'data_kind': 'synthetic', 'source': 'synthetic', 'base_card': 'base', 'mutation_id': 'rail'}}


def test_synthetic_shared_source_is_filtered_without_changing_original_pool(tmp_path):
    from stgtrain.cards import Card
    cards = {'held': Card('held', tmp_path, {'source': 'th06', 'source_ref': 'f:10-20'}),
             'base': Card('base', tmp_path, {'source': 'th06', 'source_ref': 'f:20-30'}),
             'variant': Card('variant', tmp_path, {'source': 'synthetic', 'base_card': 'base', 'source_ref': 'f:20-30'})}
    assert [s.image for s in train_starts(cards, {'held'}, [2])] == ['base']


def test_standalone_specialist_metadata_exception_is_strict_and_heldout_is_always_excluded(tmp_path):
    from stgtrain.cards import card_manifest, synthetic_cards

    root = tmp_path / 'cards'
    good = root / 'specialist_held'
    good.mkdir(parents=True)
    (good / 'main.ecl').write_text('sub main() {}')
    (good / 'meta.toml').write_text('''
title = "Held specialist"
source = "synthetic"
data_kind = "synthetic"
synthetic_kind = "laser_specialist"
generation_mode = "standalone"
family = "sweep"
layout_id = "specialist_held"
split = "held-out"
contract_version = 1
ranks = [0, 3]
marks = [0]
time_limit = 1800
tags = ["laser", "specialist"]
''')
    train = root / 'specialist_train'
    train.mkdir()
    (train / 'main.ecl').write_text('sub main() {}')
    (train / 'meta.toml').write_text((good / 'meta.toml').read_text().replace('held-out', 'train').replace('specialist_held', 'specialist_train'))

    cards = discover(root)
    assert [start.image for start in train_starts(cards, set(), [0, 3])] == ['specialist_train', 'specialist_train']
    assert card_manifest(cards)['specialist_held']['synthetic_kind'] == 'laser_specialist'

    variant = root / 'variant'
    variant.mkdir()
    (variant / 'main.ecl').write_text('sub main() {}')
    (variant / 'meta.toml').write_text('source="synthetic"\nbase_card="base"')
    (good / 'meta.toml').write_text('enabled=false\n' + (good / 'meta.toml').read_text())
    assert set(synthetic_cards(root, 'overlay')) == {'variant'}
    assert set(synthetic_cards(root, 'laser_specialist')) == {'specialist_train'}


@pytest.mark.parametrize('field,value,message', [
    ('family', '"unknown"', 'family'),
    ('split', '"dev"', 'split'),
    ('contract_version', '2', 'contract_version'),
    ('ranks', '[0, 4]', 'ranks'),
    ('base_card', '"invented"', 'base_card'),
    ('source_ref', '"fake:1-2"', 'source_ref'),
    ('generation_mode', '"overlay"', 'generation_mode'),
])
def test_standalone_specialist_rejects_invalid_or_forged_metadata(tmp_path, field, value, message):
    root = tmp_path / 'cards'
    card = root / 'bad'
    card.mkdir(parents=True)
    (card / 'main.ecl').write_text('sub main() {}')
    metadata = '''
title = "Specialist"
source = "synthetic"
data_kind = "synthetic"
synthetic_kind = "laser_specialist"
generation_mode = "standalone"
family = "stagger"
layout_id = "bad"
split = "train"
contract_version = 1
ranks = [0, 3]
marks = [0]
time_limit = 1800
tags = ["laser", "specialist"]
'''
    lines = metadata.splitlines()
    line = next((line for line in lines if line.startswith(field + ' =')), None)
    result = metadata.replace(line, f'{field} = {value}') if line else metadata + f'\n{field} = {value}\n'
    (card / 'meta.toml').write_text(result)
    with pytest.raises(ValueError, match=message):
        discover(root)


def test_ordinary_synthetic_still_requires_base_card(tmp_path):
    card = tmp_path / 'synthetic'
    card.mkdir()
    (card / 'main.ecl').write_text('sub main() {}')
    (card / 'meta.toml').write_text('source="synthetic"\ndata_kind="synthetic"')
    with pytest.raises(ValueError, match='base_card'):
        discover(tmp_path)


@pytest.mark.parametrize("original_source", ["th07", "th14", "th15", "th16", "th18"])
def test_source_tree_filters_metadata_and_skips_disabled(tmp_path, original_source):
    from stgtrain.cards import configured_cards

    for folder, name, meta in [
        (original_source, 'modern', f'source="{original_source}"\ntags=["ring"]'),
        ('synthetic', 'new_pattern', 'source="synthetic"\ngeneration_mode="standalone"\ntags=["laser"]'),
        ('synthetic', 'paused', 'source="synthetic"\ngeneration_mode="standalone"\nenabled=false'),
    ]:
        card = tmp_path / folder / name
        card.mkdir(parents=True)
        (card / 'main.ecl').write_text('sub main() {}')
        (card / 'meta.toml').write_text(meta)
    assert set(discover(tmp_path)) == {'modern', 'new_pattern'}
    assert discover(tmp_path)['modern'].data_kind == 'original'
    assert set(discover(tmp_path, include_disabled=True)) == {'modern', 'new_pattern', 'paused'}
    cards = configured_cards({'cards_dir': tmp_path, 'card_filter': {'sources': ['synthetic'], 'tags': ['laser']}})
    assert list(cards) == ['new_pattern']
    assert [s.image for s in train_starts(cards, set(), [2])] == ['new_pattern']


def test_generic_standalone_heldout_and_variant_selection(tmp_path):
    from stgtrain.cards import configured_cards

    for name, extra in [('variant', 'base_card="base"'),
                        ('held', 'generation_mode="standalone"\nsplit="held-out"'),
                        ('special', 'generation_mode="standalone"\nsynthetic_kind="drill"')]:
        card = tmp_path / name
        card.mkdir()
        (card / 'main.ecl').write_text('sub main() {}')
        (card / 'meta.toml').write_text('source="synthetic"\n' + extra)
    cards = configured_cards({'cards_dir': tmp_path, 'card_filter': {'exclude_synthetic_kinds': ['drill']}})
    assert set(cards) == {'variant', 'held'}
    assert [s.image for s in train_starts(cards, set(), [2])] == ['variant']
    assert list(configured_cards({'cards_dir': tmp_path, 'card_filter': {'ids': ['held']}})) == ['held']


def test_configured_card_order_preserves_original_variant_standalone_groups(tmp_path):
    from stgtrain.cards import configured_cards

    for source, name, extra in [('th06', 'z_original', ''),
                                ('synthetic', 'b_variant', 'base_card="z_original"'),
                                ('synthetic', 'a_standalone', 'generation_mode="standalone"')]:
        card = tmp_path / source / name
        card.mkdir(parents=True)
        (card / 'main.ecl').write_text('sub main() {}')
        (card / 'meta.toml').write_text(f'source="{source}"\n{extra}')
    env = {'cards_dir': tmp_path, 'card_filter': {'sources': ['th06', 'synthetic']}}
    assert list(configured_cards(env)) == ['z_original', 'b_variant', 'a_standalone']


def test_card_pool_selection_is_strict_and_preserves_legacy_custom_directories(tmp_path):
    from stgtrain.cards import configured_cards

    for name, marking in [('verified', 'verified=true'),
                          ('unverified', 'verified=false'),
                          ('unmarked', ''),
                          ('paused', 'verified=true\nenabled=false')]:
        card = tmp_path / name
        card.mkdir()
        (card / 'main.ecl').write_text('sub main() {}')
        (card / 'meta.toml').write_text(marking)
    env = {'cards_dir': tmp_path}
    assert set(configured_cards(env)) == {'verified', 'unverified', 'unmarked'}
    assert set(configured_cards(dict(env, card_pool='verified'))) == {'verified'}
    assert set(configured_cards(dict(env, card_pool='full'))) == {'verified', 'unverified', 'unmarked'}
    with pytest.raises(FileNotFoundError, match='missing'):
        configured_cards({'cards_dir': [tmp_path, tmp_path / 'missing']})
    (tmp_path / 'unmarked' / 'meta.toml').write_text('verified=1')
    with pytest.raises(ValueError, match='verified'):
        discover(tmp_path)


def test_repository_pools_have_expected_membership_and_extra_ranks():
    from collections import Counter
    from pathlib import Path
    from stgtrain.cards import configured_cards

    env = {'cards_dir': Path(__file__).resolve().parents[1] / 'cards'}
    full = configured_cards(dict(env, card_pool='full'))
    verified = configured_cards(dict(env, card_pool='verified'))
    assert configured_cards(env).keys() == full.keys()
    assert Counter(c.meta['source'] for c in full.values()) == {
        'th06': 166, 'th07': 2, 'th14': 124, 'th15': 128, 'th16': 110, 'th17': 122, 'th18': 110, 'synthetic': 47}
    assert Counter(c.meta['source'] for c in verified.values()) == {
        'th06': 166, 'th07': 2, 'th17': 122, 'th18': 6, 'synthetic': 47}
    assert {c.id for c in verified.values() if c.meta['source'] == 'th18'} == {
        'th18_s1_b2', 'th18_s1_b4', 'th18_s2_b2', 'th18_s2_b4', 'th18_s3_b2', 'th18_s5_b2'}
    assert set(verified) < set(full)
    for uid in ('th07_s1_w01', 'th07_s6_b6'):
        assert verified[uid].meta['ranks'] == [0, 3]
    th17_ids = {f'th17_s1_w{i:02}' for i in range(1, 11)}
    th17_ids.update(f'th17_s1_{suffix}' for suffix in ('mb1', 'b1', 'b2', 'b3'))
    th17_ids.update(f'th17_s2_w{i:02}' for i in range(1, 11))
    th17_ids.update(f'th17_s2_{suffix}' for suffix in ('mb1', 'b1', 'b2', 'b3', 'b4', 'b5'))
    th17_ids.update(f'th17_s3_w{i:02}' for i in range(1, 15))
    th17_ids.add('th17_s3_mb1')
    th17_ids.update(f'th17_s3_b{i}' for i in range(1, 7))
    th17_ids.update(f'th17_s4_w{i:02}' for i in range(1, 11))
    th17_ids.update(f'th17_s4_{suffix}' for suffix in ('mb1', 'b1', 'b3', 'b4', 'b5'))
    th17_ids.update(f'th17_s5_w{i:02}' for i in (1, 2, 3, 5, 6))
    th17_ids.add('th17_s5_mb1')
    th17_ids.update(f'th17_s5_b{i}' for i in range(1, 8))
    th17_ids.update(f'th17_s6_w{i:02}' for i in range(1, 5))
    th17_ids.add('th17_s6_mb1')
    th17_ids.update(f'th17_s6_b{i}' for i in (1, 2, 3, 5, 7, 8, 9, 10, 11))
    extra_ids = {f'th17_s7_w{i:02}' for i in range(1, 9)}
    extra_ids.update(f'th17_s7_mb{i}' for i in range(1, 4))
    extra_ids.update(f'th17_s7_b{i}' for i in range(1, 19))
    th17_ids.update(extra_ids)
    assert all(verified[uid].meta['ranks'] == [4, 4] for uid in extra_ids)
    assert {c.id for c in verified.values() if c.meta['source'] == 'th17'} == th17_ids
    assert len(discover(env['cards_dir'], include_disabled=True)) == 812
    assert all(c.meta.get('force_enemy_invulnerable_by_default', False) is False
               for c in full.values() if c.data_kind == 'original')
    for suffix in ('b4', 'b15', 'b18', 'mb3'):
        assert full[f'th16_s7_{suffix}'].meta['ranks'] == [4, 4]
