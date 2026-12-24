#!/usr/bin/env python3
"""Keeps Licenses/LEAN-Libraries.txt complete: the licences of the libraries that come with QuantConnect's LEAN.

  licences.py --check   stops the build if a library in build/engine is not listed. Works offline; helpers.sh runs it.
  licences.py           writes the file again, fetching the texts from each project. Needs the gh command line tool.

Run it after Packaging/helpers.sh has built the engine once.
"""
import base64
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT, ENGINE, ASSETS = ROOT / "Licenses/LEAN-Libraries.txt", ROOT / "build/engine", ROOT / "Engine/obj/project.assets.json"

# package name prefix: (licence, repository, files to print). The Apache text is the same for all and printed once at the end,
# so Apache projects list only their notices.
KNOWN = {
    "Accord": ("LGPL-2.1", "accord-net/framework", "LICENSE"),
    "AsyncIO": ("MPL-2.0", "somdoron/AsyncIO", "LICENSE.md"),
    "CloneExtensions": ("Apache-2.0", "MarcinJuraszek/CloneExtensions", None),
    "CsvHelper": ("Apache-2.0", "JoshClose/CsvHelper", "LICENSE.txt"),
    "DotNetZip": ("MS-PL", "haf/DotNetZip.Semverd", "LICENSE NOTICE"),
    "DynamicInterop": ("MIT", "jmp75/dynamic-interop-dll", "License.txt"),
    "DynamicObj": ("MIT", "CSBiology/DynamicObj", "LICENSE"),
    "FSharp.Core": ("MIT", "dotnet/fsharp", "License.txt"),
    "Giraffe.ViewEngine": ("Apache-2.0", "giraffe-fsharp/Giraffe.ViewEngine", None),
    "Humanizer": ("MIT", "Humanizr/Humanizer", "license.txt"),
    "MathNet.Numerics": ("MIT", "mathnet/mathnet-numerics", "LICENSE.md"),
    "McMaster.Extensions.CommandLineUtils": ("Apache-2.0", "natemcmaster/CommandLineUtils", "NOTICE.txt"),
    "Microsoft.CodeAnalysis": ("MIT", "dotnet/roslyn", "License.txt"),
    "Microsoft.DotNet.Interactive": ("MIT", "dotnet/interactive", "License.txt"),
    "Microsoft.IO.RecyclableMemoryStream": ("MIT", "microsoft/Microsoft.IO.RecyclableMemoryStream", "LICENSE"),
    "Microsoft.AspNetCore": ("Apache-2.0", "dotnet/aspnetcore", None),
    "NaCl.Net": ("MPL-2.0", "somdoron/NaCl.net", "LICENSE.md"),
    "NetMQ": ("LGPL-3.0 with a linking exception", "zeromq/netmq", "COPYING.LESSER"),
    "Newtonsoft.Json": ("MIT", "JamesNK/Newtonsoft.Json", "LICENSE.md"),
    "NodaTime": ("Apache-2.0", "nodatime/nodatime", "NOTICE.txt"),
    "Plotly.NET": ("MIT", "plotly/Plotly.NET", "LICENSE"),
    "QLNet": ("BSD-3-Clause", "amaggiulli/QLNet", "LICENSE"),
    "QuantConnect.pythonnet": ("MIT", "pythonnet/pythonnet", "LICENSE"),
    "RestSharp": ("Apache-2.0", "restsharp/RestSharp", None),
    "SharpZipLib": ("MIT", "icsharpcode/SharpZipLib", "LICENSE.txt"),
    "System.CommandLine": ("MIT", "dotnet/command-line-api", "LICENSE.md"),
    "System.Reactive": ("MIT", "dotnet/reactive", "LICENSE"),
    "fasterflect": ("Apache-2.0", "buunguyen/fasterflect", None),
    "protobuf-net": ("Apache-2.0 and BSD", "protobuf-net/protobuf-net", "Licence.txt"),
    # everything else from Microsoft is part of .NET itself
    "Microsoft.": ("MIT", "dotnet/runtime", "LICENSE.TXT"),
    "System.": ("MIT", "dotnet/runtime", "LICENSE.TXT"),
}
FULL = {"Apache-2.0": "apache-2.0", "GPL-3.0, which the LGPL-3.0 builds on": "gpl-3.0"}


def shipped():
    """Packages with a file in build/engine, and any file that belongs to nothing we know."""
    owner = {}
    for target in json.loads(ASSETS.read_text())["targets"].values():
        for package, info in target.items():
            for kind in ("runtime", "runtimeTargets", "native"):
                for file in info.get(kind, {}):
                    owner.setdefault(Path(file).name.lower(), set()).add((package, info["type"]))
    packages, strays = set(), []
    for file in ENGINE.glob("*.dll"):
        owners = owner.get(file.name.lower(), set())
        packages |= {p for p, kind in owners if kind == "package"}
        if not owners and not re.match(r"(QuantConnect|groat-engine|System|Microsoft|mscorlib|netstandard|WindowsBase)\b", file.name):
            strays.append(file.name)
    return sorted(packages, key=str.lower), strays


def known(package):
    name = package.split("/")[0]
    return next((KNOWN[k] for k in sorted(KNOWN, key=len, reverse=True) if name.lower().startswith(k.lower())), None)


def gh(path):
    return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout)


def main():
    packages, strays = shipped()
    missing = strays + [p for p in packages if not known(p)]
    if missing:
        sys.exit("No licence is known for: " + ", ".join(missing) + ". Add them to Packaging/licences.py")
    if "--check" in sys.argv:
        listed = OUT.read_text() if OUT.exists() else ""
        absent = [p for p in packages if f"{p.split('/')[0]} {p.split('/')[1]} " not in listed]
        if absent:
            sys.exit("Licenses/LEAN-Libraries.txt does not list: " + ", ".join(absent) + ". Run Packaging/licences.py")
        print(f"Licences are listed for all {len(packages)} libraries that come with LEAN.")
        return

    out = ["Libraries that come with QuantConnect's LEAN, the backtest engine inside Groat.", "",
           "Each keeps its own licence, printed below. Nothing in Groat's licence limits the rights these give you.",
           "The LGPL libraries are separate files in Groat.app/Contents/Resources/engine. You may replace them with your",
           "own changed versions, and reverse engineer the app as far as needed to debug such changes. After replacing a",
           "file, sign the app again: codesign --force --deep --sign - Groat.app", "",
           "The source code of every library, at the version used, is at the address next to it.", ""]
    for p in packages:
        name, version = p.split("/")
        licence, repo, _ = known(p)
        out.append(f"{name} {version} | {licence} | https://github.com/{repo}")
    for repo, files, licence in sorted({(known(p)[1], known(p)[2], known(p)[0]) for p in packages if known(p)[2]}):
        for file in files.split():
            text = base64.b64decode(gh(f"repos/{repo}/contents/{file}")["content"]).decode("utf-8-sig")
            out += ["", "=" * 100, f"{repo}, {file} ({licence})", "=" * 100, "", text.replace("\r\n", "\n").strip()]
    for title, key in FULL.items():
        out += ["", "=" * 100, title, "=" * 100, "", gh(f"licenses/{key}")["body"].strip()]
    OUT.write_text("\n".join(out) + "\n")
    print(f"Wrote {OUT.relative_to(ROOT)} for {len(packages)} libraries")


main()
