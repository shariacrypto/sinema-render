"""rencana.py <minta.txt>       → film= untuk film-riset.yml (12 mesin × 4 potongan dari 48; "<id> <run>" melewati mesin yang semua potongannya sudah jadi di run itu)
rencana.py urut <folder seg> → nama potongan berurutan; gagal bila ada celah. p_NN = potongan ke-NN dari 24 (lama), q_NN = dari 48,
r_NN = dari 96 (dipakai saat melanjutkan: mesin yang belum jadi dibelah dua supaya tidak kena batas waktu job)."""
import json, os, pathlib, re, subprocess, sys


def sudah(run, id):
    r = os.environ["GITHUB_REPOSITORY"]
    art, hal = [], 1
    while True:
        d = json.loads(subprocess.run(["gh", "api", f"repos/{r}/actions/runs/{run}/artifacts?per_page=100&page={hal}"], check=True, capture_output=True, text=True).stdout)["artifacts"]
        art += d; hal += 1
        if len(d) < 100: break
    m = set()
    for a in art:
        c = re.fullmatch(re.escape(f"film-{id}-") + r"(m|nr|n|)(\d+)", a["name"])
        if c and not a["expired"]: j = int(c[2]); n = {"m": 4, "nr": 4}.get(c[1], 8); m |= set(range(n * j, n * j + n))   # satuan 1/96
    return m


def urut(folder):
    ada = {p.stem for p in pathlib.Path(folder).glob("*.enc") if p.stat().st_size}; k, out = 0, []
    while k < 96:
        if f"r_{k:02d}" in ada: out.append(f"r_{k:02d}"); k += 1
        elif k % 2 == 0 and f"q_{k // 2:02d}" in ada: out.append(f"q_{k // 2:02d}"); k += 2
        elif k % 4 == 0 and f"p_{k // 4:02d}" in ada: out.append(f"p_{k // 4:02d}"); k += 4
        else: raise SystemExit(f"potongan {k}/96 tidak ada")
    return out


if sys.argv[1] == "urut": print(" ".join(urut(sys.argv[2])))
else:
    film = []
    for b in pathlib.Path(sys.argv[1]).read_text().splitlines()[1:]:
        if not b.strip(): continue
        c = re.fullmatch(r"([0-9a-z-]+)(?: (\d+))?", b.strip())
        if not c: raise SystemExit(f"::error::baris tidak sah: {b}")
        ada = sudah(c[2], c[1]) if c[2] else set()
        film.append({"id": c[1], "run": c[2] or "", "kerja": json.dumps([f"r{m}" for m in range(24) if not set(range(4 * m, 4 * m + 4)) <= ada] if c[2] else [str(m) for m in range(12)])})
    if not film: raise SystemExit("::error::tidak ada id")
    print("film=" + json.dumps(film))
