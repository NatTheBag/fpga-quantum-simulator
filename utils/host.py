# we want to use pyserial to communicate with the fpga's uart. 

from __future__ import annotations
import struct, time
import numpy as np

CLOCK_HZ = 25_000_000
BAUD = 115_200 # see uart port in rtl...

# define commands via bitstream

def cmd_identify() -> bytes: 
    return b"I"

def cmd_matrices(matrices) -> bytes: 
    return b"M" + struct.pack(f"<H{8*len(matrices)}h", len(matrices), *(v for m in matrices for v in m))
# so the format is: format header M concatenated with struct (littl-end, unsigned 2 byte short count, with each matrix having 8 numbers 2 byte each)

def cmd_load(words) -> bytes: 
    return b"P" + struct.pack(f"<H{len(words)}H", len(words), *(w for w in words))
#NOTE truncate to 16 bit to avoid overflow 

def cmd_run(nq:int) -> bytes:
    return b"R" + bytes([nq])

def cmd_continue() -> bytes: 
    return b"C"

def cmd_stream() -> bytes: 
    return b"S"
def stream_len(nq:int) -> int:
    return 8 << (nq-1)

