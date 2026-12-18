"""Names the words scan printed and sorts them, most used first.

usage: group.py <scan output> [how many lines]
Needs llvm-mc on PATH. Words llvm-mc cannot read are data kept among the code and are only
counted. Programs use an optional CPU feature only after asking the CPU whether it has it, and
the emulator reports just FP, NEON, AES, PMULL and atomics (AT_HWCAP 0x11f in kernel/exec.c),
so instructions of the other features are listed apart: they are not reached.
"""
import collections
import re
import subprocess
import sys

# Instructions of optional features the emulator does not report (SVE, SME, dot product, GCS,
# DIT, SB, RCPC2, JSCVT, FP16 and more). Extend it when a new one shows up and is checked.
OPTIONAL = re.compile(
    r"\b[zp]\d+\b|\bza\b|mul vl|\bvl\d|"
    r"^(rdvl|addvl|addpl|addsvl|addspl|rdsvl|cnt[bhwd]|inc[bhwd]|dec[bhwd]|ptrue|setffr|wrffr|rdffr|"
    r"movprfx|smstart|smstop|zero|[su]dot|usdot|sudot|gcs\w*|sb|ldapur\w*|stlur\w*|fjcvtzs|"
    r"bfcvt\w*|bfdot|bfmmla|bfmlal\w*|[su]mmla|usmmla|frint(32|64)[xz]|"
    r"sm3\w*|sm4\w*|bcax|eor3|xar|rax1|sha512\w*|sqrdml[as]h|fcmla|fcadd|fmlal\w*|fmlsl\w*|fdot|"
    r"stg|st2g|stzg|stz2g|ldg|irg|gmi|subp|subps|addg|subg|ldra[ab]|"
    r"cb(eq|ne|gt|ge|hi|hs|lt|le|lo|ls)|cb[bh]\w+|bc\.\w+|ldtp|sttp|ldtnp|sttnp|cpy\w+|set[pme]\w*)$|"
    r"GCSPR|TPIDR2_EL0|\bDIT\b|MIDR_EL1|ID_AA64\w+"
)


def main():
    rows = [line.split() for line in open(sys.argv[1]) if line.strip()]
    limit = int(sys.argv[2]) if len(sys.argv) > 2 else 40
    words = [int(w, 16) for w, _ in rows]
    counts = [int(c) for _, c in rows]
    src = "\n".join(",".join("0x%02x" % ((w >> s) & 255) for s in (0, 8, 16, 24)) for w in words)
    out = subprocess.run(["llvm-mc", "--disassemble", "-triple=aarch64", "-mattr=+all"],
                         input=src, capture_output=True, text=True)
    lines = [l.strip() for l in out.stdout.splitlines() if l.startswith("\t")]
    data = {int(m) - 1 for m in re.findall(r"<stdin>:(\d+):\d+: (?:error|warning): invalid instruction encoding", out.stderr)}
    readable = [i for i in range(len(words)) if i not in data]
    if len(readable) != len(lines):
        sys.exit("llvm-mc output did not line up with the words")

    groups = {True: collections.defaultdict(lambda: [0, 0, None]), False: collections.defaultdict(lambda: [0, 0, None])}
    for i, text in zip(readable, lines):
        mnemonic, _, operands = text.partition("\t") if "\t" in text else text.partition(" ")
        mnemonic = mnemonic.strip()
        if mnemonic == "udf":   # zeros: padding between functions
            data.add(i)
            continue
        optional = bool(OPTIONAL.search(mnemonic) or OPTIONAL.search(operands))
        shapes = sorted(set(re.findall(r"\.(\d*[bhsdq])\b", operands)))
        key = mnemonic + (" ." + "/".join(shapes) if shapes else "")
        g = groups[optional][key]
        g[0] += counts[i]
        g[1] += 1
        if g[2] is None or counts[i] > g[2][1]:
            g[2] = ("%08x" % words[i], counts[i], " ".join(text.split()))

    def show(g):
        for key, (uses, forms, ex) in sorted(g.items(), key=lambda kv: -kv[1][0])[:limit]:
            print("  %7d uses %5d forms  %-22s e.g. %s  %s" % (uses, forms, key, ex[0], ex[2]))

    if groups[False]:
        print("Would stop with \"Illegal instruction\" if reached:")
        show(groups[False])
    else:
        print("Nothing the emulator would stop on, outside optional CPU features.")
    print("Optional CPU features the emulator does not report (not reached): %d kinds, %d uses"
          % (len(groups[True]), sum(v[0] for v in groups[True].values())))
    print("Data and padding among the code: %d distinct words" % len(data))
    sys.exit(1 if groups[False] else 0)


main()
