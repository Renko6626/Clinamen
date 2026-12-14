"""作品标记与可编码时限，共用在卡库加载和转写验收。"""

import re

# TH06 保留既有 3000 帧练习限制，其余作品使用引擎的 u16 计时字段。
_TIME_LIMITS = {"th06": 3000, "th07": 65535, "th14": 65535, "th15": 65535,
                "th16": 65535, "th17": 65535, "th18": 65535}
ORIGINAL_SOURCES = tuple(_TIME_LIMITS)
_CARD_ID = re.compile(r"(th\d{2})_s([1-8])_(?:w|mb|b)\d{1,2}", re.ASCII)


def time_limit_for(source: str) -> int:
    return _TIME_LIMITS[source]


def original_source(uid: str) -> str | None:
    match = _CARD_ID.fullmatch(uid)
    if not match or match[1] not in _TIME_LIMITS:
        return None
    if match[2] == "8" and match[1] != "th07":  # 妖妖梦 Phantasm
        return None
    return match[1]
