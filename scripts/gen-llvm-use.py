#!/usr/bin/env python3
import portage

# Connect to the porttree (ebuild repository)
portdb = portage.db[portage.root]["porttree"].dbapi
categories = ("llvm-core", "llvm-runtimes")
repo = "gentoo"

# Collect unique category/package:slot entries from ::gentoo
slotted_atoms = set()

for cat in categories:
  for cp in portdb.cp_list(cat, mytree=portdb.getRepositoryPath(repo)):
    cpvs = portdb.cp_list(cp, mytree=portdb.getRepositoryPath(repo))
    for cpv in cpvs:
      # Retrieve the SLOT metadata for each ebuild in ::gentoo
      (slot,) = portdb.aux_get(cpv, ["SLOT"], myrepo=repo)
      # Strip sub-slot (e.g., "21/21.1" -> "21")
      main_slot = slot.split("/")[0]

      if main_slot == "0":
        slotted_atoms.add(f"{cp}::gentoo")
      else:
        slotted_atoms.add(f"{cp}:{main_slot}::gentoo")

# Sort and output formatted lines ready for package.use
for atom in sorted(slotted_atoms):
  print(f"{atom:<42} # <USE_FLAGS>")
