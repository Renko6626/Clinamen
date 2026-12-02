#!/usr/bin/env python3
"""Build the local TH18 v1.00a package for the inherited-curriculum MQ-Global u5500."""
import argparse
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from build import put, sha, verify_closure
from build_probe import MODEL_PATH as LEGACY_MODEL_PATH, PREFIX, PROTOCOL_SOURCES, SOURCES, encoded

BASE_SHA256 = "de04b74e0b684e27157aa2ce61372fcca65b3dfa39801043ab1509dc77c79802"
CHECKPOINT_SHA256 = "e2b4176da9d0142255a69be046ddc02693c22fc6e1ddaac027289198d60a3dcd"
MODEL_PATH = "model/mq-global-u5500.onnx"
INPUTS = (
    ("bullets", "float32", [1024, 5]), ("bullets_mask", "bool", [1024]),
    ("enemies", "float32", [256, 6]), ("enemies_mask", "bool", [256]),
    ("player", "float32", [5]), ("target", "float32", [2]),
    ("prev_action", "int64", [1]), ("dir_held", "int64", [1]),
    ("slow_held", "int64", [1]), ("lasers", "float32", [64, 12]),
    ("lasers_mask", "bool", [64]), ("laser_start_len", "float32", [64]),
)
GUIDE = """TH18 AI · MQ-Global u5500

1. 完整解压 TH18-AI 文件夹到可写的短路径，例如 D:\\TH18-AI-u5500。
2. 双击 TH18-AI.exe，首次选择自己已有的 TH18 v1.00a 原版 th18.exe。
3. 进入关卡后按 F10。从 MANUAL（手动）切到 AUTO（自由躲弹），再按切到 BYPASS（跟随敌人），再按回到手动。

AUTO 不按左键时，模型的目标点是自机当前位置。按住鼠标左键可引导；BYPASS 默认横向跟随 Boss，
没有可碰撞 Boss 时跟随普通敌人，弹幕压力大时暂时改成自由躲弹。
方向键或 Shift 手动输入优先。C、D、X 由玩家操作，自动炸弹关闭。
遇到当前适配器未支持的几何形状时，AI 暂时交回手动。AI 接管时录制的录像可能无法正确回放。

本包采用继承课程的 MQ-Global u5500（graph 8，1024 行子弹输入，18 个移动动作）。
建议使用 Windows 10 22H2 或 Windows 11。包含 x86 ONNX Runtime 1.22、thcrap 与配套运行库。
游戏文件需自备。启动器只接受清单中匹配的 v1.00a 原版程序。
Windows 游戏内行为仍待实测。

重新选择游戏可删除包内 game-path.txt，或将 th18.exe 拖到 TH18-AI.exe 上。
发生加载或控制问题时，检查游戏目录下的 stg-ai.log（含 [onnx] 和 [probe]），
以及包内 thcrap/logs/thcrap_log.txt。包内 provenance.json 记录模型和依赖来源。
"""


def source_files(args):
    renkolab = (*SOURCES, "mods/th06nc/autoplay/native/policy.h",
               "mods/_shared/stg-ai/native/Makefile", "mods/_shared/stg-ai/native/stg_ai.def",
               "mods/_shared/stg-ai/native/thcrap_bp.h",
               "mods/th16.v1.00a/autoplay/native/extract.c",
               "mods/th16.v1.00a/autoplay/native/extract.h",
               "mods/th16.v1.00a/autoplay/native/tests/test_extract.c")
    protocol = (*PROTOCOL_SOURCES, "c/vendor/README.md", "c/vendor/onnxruntime_c_api.h")
    portable = Path(__file__).parent
    files = {name: (args.source / name).read_bytes() for name in renkolab}
    files.update({"stg-agent-proto/" + name: (args.protocol_source / name).read_bytes() for name in protocol})
    files.update({name: (portable / name).read_bytes()
                  for name in ("README.md", "Makefile", "launcher.c", "build_global.py")})
    files["stgtrain/" + args.export_source.name] = args.export_source.read_bytes()
    return files


def build(args):
    if args.base.resolve() == args.output.resolve():
        raise ValueError("Use a separate path for the u5500 ZIP")
    if sha(args.base.read_bytes()) != BASE_SHA256:
        raise ValueError("Expected the original TH18 r5 ZIP")
    with ZipFile(args.base) as base:
        if base.testzip() is not None:
            raise ValueError("Base ZIP CRC failed")
        files = {name[len(PREFIX):]: base.read(name) for name in base.namelist()
                 if name.startswith(PREFIX) and not name.endswith("/")}
    model = args.model.read_bytes()
    manifest = json.loads(args.manifest.read_bytes())
    inputs = [{"name": name, "dtype": dtype, "shape": shape} for name, dtype, shape in INPUTS]
    outputs = [{"name": "logits", "dtype": "float32", "shape": [18]}]
    if (manifest.get("graph_version") != 8 or manifest.get("inputs") != inputs
            or manifest.get("outputs") != outputs or manifest.get("update") != 5500
            or manifest.get("action_table_version") != 1 or manifest.get("frame_skip") != 1
            or manifest.get("intent") != "follow_player_v1"
            or manifest.get("motor") != {"enabled": True, "hold": [2, 6], "delay": [0, 2], "slow": True}
            or manifest.get("sha256") != {"checkpoint": CHECKPOINT_SHA256, "onnx": sha(model)}):
        raise ValueError("Expected graph 8 with the u5500 checkpoint, 1024 bullet rows and 18 logits")
    launcher = args.launcher.read_bytes()
    model_path_utf16 = (MODEL_PATH.replace("/", "\\") + "\0").encode("utf-16le")
    if model_path_utf16 not in launcher:
        raise ValueError("Build launcher with MODEL_FILE=mq-global-u5500.onnx")

    for name in (LEGACY_MODEL_PATH, LEGACY_MODEL_PATH.removesuffix(".onnx") + ".manifest.json",
                 "SHA256SUMS", "诊断说明.txt", "source/stgtrain/export_onnx.py"):
        files.pop(name)
    files.update({
        "TH18-AI.exe": launcher,
        "thcrap/bin/stg_ai.dll": args.dll.read_bytes(),
        MODEL_PATH: model,
        MODEL_PATH.removesuffix(".onnx") + ".manifest.json": encoded({**manifest, "onnx": Path(MODEL_PATH).name}),
        "使用说明.txt": GUIDE.encode("utf-8-sig"),
    })
    sources = source_files(args)
    files.update({"source/" + name: data for name, data in sources.items()})
    with TemporaryDirectory(prefix="th18-global-check-") as temporary:
        root = Path(temporary)
        for name, data in files.items():
            put(root, name, data)
        closure = verify_closure(root)

    provenance = json.loads(files["provenance.json"])
    for obsolete in ("diagnostic", "protocol_sources_sha256", "export_source_sha256"):
        provenance.pop(obsolete)
    provenance.update(
        base_zip_sha256=BASE_SHA256,
        launcher_sha256=sha(launcher),
        model={"path": MODEL_PATH, "sha256": sha(model), "graph_version": 8,
               "bullet_rows": 1024, "checkpoint_sha256": CHECKPOINT_SHA256},
        sources_sha256={name: sha(data) for name, data in sources.items()},
        binaries_sha256={name: sha(files[name]) for name in closure},
        x86_imports=closure,
    )
    files["provenance.json"] = encoded(provenance)
    files["SHA256SUMS"] = "".join(f"{sha(data)}  {name}\n" for name, data in sorted(files.items())).encode()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent, prefix=".th18-global-") as temporary:
        archive_path = Path(temporary) / args.output.name
        with ZipFile(archive_path, "w", compression=ZIP_DEFLATED, compresslevel=9) as archive:
            for name, data in sorted(files.items()):
                entry = ZipInfo(PREFIX + name, (2026, 11, 22, 0, 0, 0))
                entry.compress_type = ZIP_DEFLATED
                entry.external_attr = 0o100644 << 16
                archive.writestr(entry, data)
            directory = ZipInfo(PREFIX + "thcrap/logs/", (2026, 11, 22, 0, 0, 0))
            directory.external_attr = (0o40755 << 16) | 0x10
            archive.writestr(directory, b"")
        with ZipFile(archive_path) as archive:
            if archive.testzip() is not None:
                raise ValueError("u5500 ZIP CRC failed")
            for name, data in files.items():
                if archive.read(PREFIX + name) != data:
                    raise ValueError(f"u5500 ZIP content mismatch: {name}")
        digest = sha(archive_path.read_bytes())
        archive_path.replace(args.output)
    args.output.with_suffix(args.output.suffix + ".sha256").write_text(
        f"{digest}  {args.output.name}\n", encoding="utf-8")
    print(json.dumps({"output": str(args.output), "bytes": args.output.stat().st_size,
                      "sha256": digest, "files": len(files), "x86_binaries": len(closure)}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("base", "launcher", "dll", "source", "protocol-source", "export-source", "model", "manifest", "output"):
        parser.add_argument("--" + name, required=True, type=Path)
    build(parser.parse_args())
