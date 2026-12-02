#!/usr/bin/env python3
"""Package an existing TH06NC build, with one model and no development files."""
import argparse
import hashlib
import json
from pathlib import Path
import struct
import zipfile


def sha(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dll", type=Path, required=True)
    parser.add_argument("--runtime", type=Path, required=True)
    parser.add_argument("--license", type=Path, required=True)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    templates = Path(__file__).resolve().parent
    manifest = json.loads(args.manifest.read_text())
    files = {
        "VCRUNTIME140_1.dll": args.dll.read_bytes(),
        "onnxruntime.dll": args.runtime.read_bytes(),
        "model.onnx": args.model.read_bytes(),
        "onnxruntime-LICENSE.txt": args.license.read_bytes(),
    }
    for name in ("README.txt", "th06nc_autoplay.ini"):
        value = (templates / name).read_text(encoding="utf-8")
        if name == "README.txt" and manifest["graph_version"] in (9, 10, 11, 12):
            quick = manifest.get("quick_frames")
            gv = manifest["graph_version"]
            if gv in (11, 12):
                model_name = f"hold6-q{quick}" if quick is not None else "hold6"
                guide_note = "，支持目标指引" if manifest.get("intent") == "mixed_v1" else ""
                if gv == 12:
                    guide_note = "，显式目标指引"
                value = value.replace(
                    "3. 模型",
                    f"3. 模型（10 Hz {model_name} u{manifest['update']}，MQ4-GRU{guide_note}）",
                ).replace(
                    "随包配置按训练设定限制方向键和低速键的切换频率。",
                    "每六个游戏逻辑帧进行一次模型决策，保留 GRU 状态；采用 18 动作无短按模式与方向/Shift 独立保持及延迟运动闸（本模型始终启用这两路运动闸）。AUTO 自由躲弹，BYPASS 优先追敌并带高弹密自动转自由，按住鼠标左键可实时指引目标点。",
                )
                if gv == 12:
                    value = value.replace(
                        "，按住鼠标左键可实时指引目标点。",
                        "。按住鼠标左键时，即使指向自机当前位置，也会传入有效目标；松开后恢复当前模式的指引。",
                    )
            else:
                hz = 15 if gv == 9 else 10
                mode = "intent4" if gv == 9 else "intent6"
                ticks_zh = "四" if gv == 9 else "六"
                model_name = f"{mode}-q{quick}" if quick is not None else mode
                value = value.replace(
                    "3. 模型",
                    f"3. 模型（{hz} Hz {model_name} u{manifest['update']}，MQ4-GRU）",
                ).replace(
                    "随包配置按训练设定限制方向键和低速键的切换频率。",
                    f"每{ticks_zh}个游戏逻辑帧进行一次模型决策，保留 GRU 状态；方向键使用长短按运动闸，Shift 保留独立保持及延迟限制（本模型始终启用这两路运动闸）。",
                )
        files[name] = value.replace("\n", "\r\n").encode("utf-8-sig")
    if sha(files["model.onnx"]) != manifest["sha256"]["onnx"]:
        raise ValueError("Model SHA256 differs from manifest")
    release_dates = {7: (2026, 10, 28), 8: (2026, 11, 22), 9: (2026, 11, 27), 10: (2026, 11, 27),
                     11: (2026, 11, 28), 12: (2026, 11, 30)}
    graph_version = manifest["graph_version"]
    if graph_version not in release_dates:
        raise ValueError(f"Unsupported TH06NC graph version: {graph_version}")
    for name in ("VCRUNTIME140_1.dll", "onnxruntime.dll"):
        data = files[name]
        pe = struct.unpack_from("<I", data, 0x3C)[0]
        if data[:2] != b"MZ" or data[pe:pe + 4] != b"PE\0\0" or struct.unpack_from("<H", data, pe + 4)[0] != 0x8664:
            raise ValueError(f"{name} is not Windows x64 PE")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    # Refuse to overwrite an earlier release accidentally.
    with zipfile.ZipFile(args.output, "x", zipfile.ZIP_DEFLATED) as archive:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name, (*release_dates[graph_version], 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data, compresslevel=9)
    with zipfile.ZipFile(args.output) as archive:
        if archive.testzip() is not None or set(archive.namelist()) != set(files):
            raise ValueError("Archive verification failed")
        for name, data in files.items():
            if archive.read(name) != data:
                raise ValueError(f"Archive bytes differ: {name}")
    digest = sha(args.output.read_bytes())
    args.output.with_suffix(".zip.sha256").write_text(f"{digest}  {args.output.name}\n")
    report = {
        "zip": args.output.name,
        "bytes": args.output.stat().st_size,
        "sha256": digest,
        "files": {name: {"bytes": len(data), "sha256": sha(data)} for name, data in sorted(files.items())},
        "inputs": {name: str(getattr(args, name).resolve()) for name in ("dll", "runtime", "license", "model", "manifest")},
        "model_manifest": manifest,
        "windows_gameplay_verified": False,
    }
    args.output.with_suffix(".release.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({key: report[key] for key in ("zip", "bytes", "sha256")}, ensure_ascii=False))
    print(f"Verified {len(files)} files, CRC and SHA256; development report saved beside ZIP")


if __name__ == "__main__":
    main()
