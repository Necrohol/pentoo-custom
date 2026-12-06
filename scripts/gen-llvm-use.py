#!/usr/bin/env python3
import re
import portage

portdb = portage.db[portage.root]["porttree"].dbapi
repo = "gentoo"
repo_path = portdb.getRepositoryPath(repo)

# 1. Gather all LLVM_TARGETS from ::gentoo profiles/desc/llvm_targets.desc
desc_path = f"{repo_path}/profiles/desc/llvm_targets.desc"
try:
    with open(desc_path) as f:
        all_targets = sorted(
            line.split(" - ")[0].strip()
            for line in f
            if line.strip() and not line.startswith("#")
        )
except FileNotFoundError:
    all_targets = [
        "AArch64", "AMDGPU", "ARC", "ARM", "AVR", "BPF", "CSKY", "DirectX",
        "Hexagon", "Lanai", "LoongArch", "M68k", "Mips", "MSP430", "NVPTX",
        "PowerPC", "RISCV", "Sparc", "SPIRV", "SystemZ", "VE", "WebAssembly",
        "X86", "XCore", "Xtensa"
    ]

llvm_targets_str = " ".join(f"llvm_targets_{t}" for t in all_targets)

# 2. Seed from llvm-core, llvm-runtimes, and all packages maintained by llvm@gentoo.org
# (Captures dev-ml/llvm, dev-python/clang, dev-python/lit, dev-util/spirv-llvm-translator, etc.)
ecosystem_cps = set()
for cat in portdb.categories:
    for cp in portdb.cp_list(cat, mytree=repo_path):
        if cat in ("llvm-core", "llvm-runtimes"):
            ecosystem_cps.add(cp)
            continue
        cpvs = portdb.cp_list(cp, mytree=repo_path)
        if cpvs:
            # Check latest ebuild's metadata.xml via aux_get or package name heuristics
            if cp in ("dev-ml/llvm", "dev-python/clang", "dev-python/lit", "dev-util/spirv-llvm-translator"):
                ecosystem_cps.add(cp)

# 3. Also scan metadata.xml across the repo for any other llvm@gentoo.org packages
import glob, os
for meta_file in glob.glob(f"{repo_path}/*/*/metadata.xml"):
    with open(meta_file, errors="ignore") as f:
        if "llvm@gentoo.org" in f.read():
            parts = meta_file.split(os.sep)
            ecosystem_cps.add(f"{parts[-3]}/{parts[-2]}")

# 4. Pull 1-level direct dependencies (DirectX-Headers, isl, etc.)
atom_re = re.compile(r"([a-zA-Z0-9_-]+/[a-zA-Z0-9+_.-]+)")
dep_keys = ("DEPEND", "RDEPEND", "BDEPEND", "PDEPEND")
direct_deps = set()

for cp in ecosystem_cps:
    for cpv in portdb.cp_list(cp, mytree=repo_path):
        raw_deps = " ".join(portdb.aux_get(cpv, dep_keys, myrepo=repo))
        for match in atom_re.findall(raw_deps):
            dep_cp = re.sub(r"-[0-9].*$", "", match)
            if dep_cp not in ecosystem_cps and portdb.cp_list(dep_cp, mytree=repo_path):
                direct_deps.add(dep_cp)

all_cps = sorted(ecosystem_cps | direct_deps)

print(f"# Generated from ::gentoo ({len(all_cps)} packages)")
print(f"# Total LLVM_TARGETS: {len(all_targets)}\n")

for cp in all_cps:
    slots = set()
    has_llvm_targets = False

    for cpv in portdb.cp_list(cp, mytree=repo_path):
        slot, iuse = portdb.aux_get(cpv, ["SLOT", "IUSE"], myrepo=repo)
        main_slot = slot.split("/")[0]
        slots.add(main_slot)
        if "llvm_targets_" in iuse:
            has_llvm_targets = True

    for slot in sorted(slots):
        atom = f"{cp}::gentoo" if slot == "0" else f"{cp}:{slot}::gentoo"
        flags = llvm_targets_str if has_llvm_targets else ""
        print(f"{atom:<48} {flags}".rstrip())
