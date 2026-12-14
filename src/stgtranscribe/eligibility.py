"""派发和收卡共用作品指南登记的搁置边界；本地 work 不参与授权。"""
from pathlib import Path
import re
import tomllib

from stgtrain.sources import original_source
from . import config

# 与各作 README / splitting / dispatch 的处置同步。序号去前导零比较。
_DEFERRED = {
    "th07": frozenset({"s4_b6", "s4_b7"}),  # 合葬、大合葬
    "th14": frozenset("""
        s2_w6 s6_b4 s6_b5 s6_b6 s6_b7 s6_b8
        s2_b2 s2_b5 s3_mb2 s3_mb3 s3_b4
        s4_mb3 s4_b1 s4_b3 s4_b5 s4_b6 s7_mb1 s7_b10 s7_b16 s4_b4
    """.split()),
    "th15": frozenset("s3_b4 s2_b4 s3_w4 s5_b4 s6_b4 s6_b9 s7_w4".split()),
    "th16": frozenset("s3_w8 s5_w4 s5_w6 s6_b8 s3_b4 s5_b2 s5_b7".split()),
    "th17": frozenset({"s1_b4", "s4_b2", "s4_b6", "s5_w4", "s6_b4", "s6_b6"}),
    "th18": frozenset("""
        s6_w8 s6_b10 s7_w7 s7_w9 s7_w10 s7_w11 s7_mb1 s7_mb2 s7_mb3
        s7_b4 s7_b6 s7_b10 s7_b12 s7_b14 s7_b17 s7_b18
    """.split()),
}


def check_task(uid: str, cards_dir: Path | None = None) -> None:
    source = original_source(uid)
    if not source:
        raise ValueError(f"未注册的原作编号：{uid}")
    stem, number = re.fullmatch(r"(s\d+_[a-z]+)(\d+)", uid.split("_", 1)[1]).groups()
    if f"{stem}{int(number)}" in _DEFERRED.get(source, ()):
        raise ValueError(f"已搁置或排除：{uid}")
    library = (cards_dir if cards_dir is not None else config.CARDS_DIR) / source
    # 波次常用两位序号；不同拼写不能绕过禁用或创建同一段的副本。
    for seq in {str(int(number)), f"{int(number):02}"}:
        existing = library / f"{source}_{stem}{seq}"
        if existing.is_symlink():
            raise ValueError(f"卡库目录是软链：{existing}")
        if existing.is_dir():
            if existing.name != uid:
                raise ValueError(f"本段已使用编号 {existing.name}")
            meta = tomllib.loads((existing / "meta.toml").read_text(encoding="utf-8"))
            if meta.get("enabled", True) is not True:
                raise ValueError(f"卡库已禁用：{uid}")
