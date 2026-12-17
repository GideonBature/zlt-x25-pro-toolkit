#!/usr/bin/env python3
"""Build a ZLT X25 PRO System Upgrade (sysupgrade) tar.gz from the dumped slot A.

Mappings come from /lib/upgrade/platform.sh on the device (IMAGE_* glob rules).
We deliberately omit the preloader partition (whole-partition dump cannot be
used as IMAGE_PRELOADER: platform writes that file at offset 262144).
"""
import os, tarfile, shutil

BASE = os.path.dirname(os.path.abspath(__file__))
DUMP = os.path.join(BASE, "dump")
OUT = os.path.join(BASE, "firmware")
os.makedirs(OUT, exist_ok=True)

# tar entry name -> source dump
MAP = {
    "MCF_OTA_1.img": "mtd10_mcf1_a.bin",
    "MCF_OTA_2.img": "mtd11_mcf2_a.bin",
    "modem.img": "mtd17_md1img_a.bin",
    "dsp.bin": "mtd18_md1dsp_a.bin",
    "spmfw.img": "mtd19_spmfw_a.bin",
    "pi_img.img": "mtd20_pi_img_a.bin",
    "dpm.img": "mtd21_dpm_a.bin",
    "medmcu.img": "mtd22_medmcu_a.bin",
    "sspm.img": "mtd23_sspm_a.bin",
    "mcupm.img": "mtd24_mcupm_a.bin",
    "lk.img": "mtd25_lk_a.bin",
    "tee.img": "mtd26_tee_a.bin",
    "boot.img": "mtd27_boot_a.bin",
    "root_ro.sig": "mtd28_rootfs_sig_a.bin",
    "rootfs.squashfs": "mtd29_rootfs_a.bin",
    "loader_ext.img": "mtd43_loader_ext_a.bin",
}

def main():
    staging = os.path.join(BASE, "fwbuild")
    if os.path.exists(staging):
        shutil.rmtree(staging)
    os.makedirs(staging)
    for newname, src in MAP.items():
        s = os.path.join(DUMP, src)
        d = os.path.join(staging, newname)
        os.link(s, d)          # hard link, no 300MB copy
        print("%-20s <- %-24s %d" % (newname, src, os.path.getsize(d)))
    # exact string from `mipc_wan_cli --at_cmd AT+QKENDC` => +QKENDC: ENDC_211028
    with open(os.path.join(staging, "vendor_info"), "w") as f:
        f.write("ENDC=ENDC_211028\n")
    out = os.path.join(OUT, "x25pro_3.5.15_sysupgrade_unlocked.tar.gz")
    with tarfile.open(out, "w:gz", compresslevel=6) as tf:
        names = list(MAP) + ["vendor_info"]
        for n in names:
            tf.add(os.path.join(staging, n), arcname=n)
    print("BUILT", out, os.path.getsize(out))

if __name__ == "__main__":
    main()
