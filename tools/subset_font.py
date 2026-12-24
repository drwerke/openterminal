#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Riduce DejaVu Sans Mono ai blocchi utili in un terminale (serve fontTools).  subset_font.py cartella_dejavu uscita"""
import sys
from fontTools import subset

UNICODES = ("20-7E,A0-36F,370-4FF,2000-209F,20A0-20CF,2100-218F,2190-23FF,2400-243F,2500-27BF,2800-28FF,E0A0-E0B3,FFFD")
for name in ("DejaVuSansMono", "DejaVuSansMono-Bold"):
    subset.main([f"{sys.argv[1]}/{name}.ttf", "--unicodes=" + UNICODES, "--layout-features=", "--name-IDs=*",
                 "--no-hinting", "--drop-tables+=FFTM", f"--output-file={sys.argv[2]}/{name}.ttf"])
