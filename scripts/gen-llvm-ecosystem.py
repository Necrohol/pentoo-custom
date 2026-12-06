#!/usr/bin/env python3
import glob
import os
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
      "AArch64",
      "AMDGPU",
      "ARC",
      "ARM",
      "AVR",
      "BPF",
      "CSKY",
      "DirectX",
      "Hexagon",
      "Lanai",
      "LoongArch",
      "M68k",
      "Mips",
      "MSP430",
      "NVPTX",
      "PowerPC",
      "RISCV",
      "Sparc",
      "SPIRV",
      "SystemZ",
      "VE",
      "WebAssembly",
      "X86",
      "XCore",
      "Xtensa",
  ]

llvm_targets_str = " ".join(f"llvm_targets_{t}" for t in all_targets)

# 2. Recommended USE flags for Clang-as-GCC symlink setups with GCC kept for package.env
recommended_flags = {
    "llvm-core/clang-toolchain-symlinks": ["native-symlinks"],
    "llvm-core/lld-toolchain-symlinks": ["native-symlinks"],
    "llvm-core/llvm-toolchain-symlinks": ["native-symlinks"],
    "llvm-core/clang-linker-config": ["default-lld"],
    "llvm-runtimes/clang-rtlib-config": ["default-compiler-rt"],
    "llvm-runtimes/clang-unwindlib-config": ["llvm-libunwind"],
    "llvm-core/clang": ["default-compiler-rt", "default-lld", "llvm-libunwind"],
    "llvm-core/clang-runtime": ["compiler-rt", "libcxx", "openmp", "polly"],
    "llvm-runtimes/libcxx": ["libunwind"],
    "llvm-runtimes/libcxxabi": ["libunwind"],
}

# Packages that collide with sys-devel/gcc when GCC remains installed for package.env
gcc_coexist_blockers = {
    "llvm-runtimes/libgcc",
}

# 3. Seed ecosystem packages
ecosystem_cps = {
    "dev-util/clazy",
    "dev-util/include-what-you-use",
    "dev-util/spirv-llvm-translator",
    "dev-ml/llvm",
    "dev-python/clang",
    "dev-python/lit",
}

for cat in ("llvm-core", "llvm-runtimes"):
  ecosystem_cps.update(portdb.cp_list(cat, mytree=repo_path))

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
      if dep_cp not in ecosystem_cps and portdb.cp_list(
          dep_cp, mytree=repo_path
      ):
        direct_deps.add(dep_cp)


def categorize(cp: str) -> str:
  if "flang" in cp:
    return "Fortran (Flang)"
  if any(k in cp for k in ("openmp", "offload", "libclc")):
    return "OpenMP & GPU Offload"
  if cp.startswith("llvm-runtimes/"):
    return "LLVM Runtimes & Sanitizers"
  if cp.startswith("llvm-core/"):
    return "Core Toolchain, Polly & Symlinks"
  if cp in ecosystem_cps:
    return "Language Bindings & Clang Tools (Clazy, IWYU, etc.)"
  return "Direct Dependencies (DirectX-Headers, isl, etc.)"


grouped = {}
for cp in sorted(ecosystem_cps | direct_deps):
  cpvs = portdb.cp_list(cp, mytree=repo_path)
  if not cpvs:
    continue
  slots = set()
  all_iuse = set()
  for cpv in cpvs:
    slot, iuse = portdb.aux_get(cpv, ["SLOT", "IUSE"], myrepo=repo)
    slots.add(slot.split("/")[0])
    all_iuse.update(flag.lstrip("+-") for flag in iuse.split())

  section = categorize(cp)
  grouped.setdefault(section, [])

  # Filter recommended flags to only those actually supported by the package's IUSE
  valid_rec = [f for f in recommended_flags.get(cp, []) if f in all_iuse]
  has_llvm_targets = any(f.startswith("llvm_targets_") for f in all_iuse)

  for slot in sorted(slots):
    atom = f"{cp}::gentoo" if slot == "0" else f"{cp}:{slot}::gentoo"
    flag_parts = []
    if valid_rec:
      flag_parts.append(" ".join(valid_rec))
    if has_llvm_targets:
      flag_parts.append(llvm_targets_str)

    line = f"{atom:<48} {' '.join(flag_parts)}".rstrip()
    if cp in gcc_coexist_blockers:
      line = f"# {line}  # Commented out: blocks sys-devel/gcc needed for package.env"
    grouped[section].append(line)

print(
    "# Generated for Clang-symlinked primary toolchain + sys-devel/gcc"
    " package.env fallback"
)
print(f"# Total LLVM_TARGETS: {len(all_targets)}\n")

for section, lines in grouped.items():
  print(f"# === {section} ===")
  print("\n".join(lines))
  print()
