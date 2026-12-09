import glob, os, struct, sys, time

MAGIC = 0x54444F47
VERSION = 1
HDR_FMT = "<iiiiiqqq16s"
HDR_SIZE = 60

def load_bin(path):
    with open(path, "rb") as f:
        data = f.read()
    if len(data) < HDR_SIZE:
        raise ValueError(f"File too small: {path}")
    magic, ver, period, lookback, count, exported, first, last, sym_raw = struct.unpack(HDR_FMT, data[:HDR_SIZE])
    if magic != MAGIC or ver != VERSION:
        raise ValueError(f"Invalid header in {path}")
    expected_size = HDR_SIZE + count * 9
    if len(data) != expected_size:
        raise ValueError(f"Size mismatch in {path}: {len(data)} != {expected_size}")
    times = struct.unpack(f"<{count}q", data[HDR_SIZE : HDR_SIZE + count * 8])
    vals  = struct.unpack(f"<{count}B", data[HDR_SIZE + count * 8 : expected_size])
    sym = sym_raw.split(b"\x00", 1)[0].decode("ascii", errors="ignore")
    return period, lookback, sym, dict(zip(times, vals))

def main():
    if len(sys.argv) < 4:
        print("Usage: python merge_bins.py <common_files_dir> <SYMBOL> <PERIOD_MINUTES>")
        sys.exit(1)

    common_dir = sys.argv[1]
    symbol = sys.argv[2]
    period = int(sys.argv[3])

    pattern = os.path.join(common_dir, f"TopDog_SETUP_MT_Stoc_{symbol}_{period}_*.bin")
    files = sorted(glob.glob(pattern))
    if not files:
        print(f"No .bin files found matching {pattern}")
        sys.exit(1)

    merged = {}
    max_lookback = 0
    for fp in files:
        p, lb, sym, bar_map = load_bin(fp)
        if sym != symbol or p != period:
            continue
        max_lookback = max(max_lookback, lb)
        merged.update(bar_map)
        print(f"  Loaded {os.path.basename(fp)}: {len(bar_map)} bars")

    sorted_times = sorted(merged.keys())
    count = len(sorted_times)
    first_ts = sorted_times[0]
    last_ts  = sorted_times[-1]

    d1 = time.strftime("%Y%m%d", time.gmtime(first_ts))
    d2 = time.strftime("%Y%m%d", time.gmtime(last_ts))

    out_name = f"TopDog_SETUP_MT_Stoc_{symbol}_{period}_{d1}_{d2}.bin"
    out_path = os.path.join(common_dir, out_name)

    sym_bytes = symbol.encode("ascii")[:15].ljust(16, b"\x00")
    header = struct.pack(HDR_FMT, MAGIC, VERSION, period, max_lookback, count, int(time.time()), first_ts, last_ts, sym_bytes)
    time_bytes = struct.pack(f"<{count}q", *sorted_times)
    val_bytes  = struct.pack(f"<{count}B", *[merged[t] for t in sorted_times])

    tmp_path = out_path + ".tmp"
    with open(tmp_path, "wb") as f:
        f.write(header + time_bytes + val_bytes)
    os.replace(tmp_path, out_path)

    # Archive partial chunk files into Archive/ so ChooseFile() picks only the merged file while preserving chunks
    archive_dir = os.path.join(common_dir, "Archive")
    os.makedirs(archive_dir, exist_ok=True)
    for fp in files:
        if os.path.abspath(fp) != os.path.abspath(out_path):
            dest_path = os.path.join(archive_dir, os.path.basename(fp))
            os.replace(fp, dest_path)
            print(f"  Archived {os.path.basename(fp)} -> Archive/")

    print(f"SUCCESS: Merged {count} bars ({d1} -> {d2}) into {out_name}")

if __name__ == "__main__":
    main()
