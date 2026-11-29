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

def unbank(banked, nq: int) -> list[int]:
    i = np.arange(1 << nq)
    return np.asarray(banked)[2 * (i >> 1) + (np.bitwise_count(i) & 1)].tolist()
#bank stream including parity using thue-morse

def parse_stream(data: bytes, nq:int) -> list[int]:
    return unbank(np.frombuffer(data, dtype = "<u4"), nq)

def words_to_state(words) -> np.ndarray: 
    w = np.asarray(words, dtype = np.uint32)
    # first 16 bits is im, last is real
    re = (w >> 16).astype(np.uint16).view(np.int16)
    im = (w & 0xFFFF).astype(np.uint16).view(np.int16) # 16 bit mask to separate. 
    return (re + 1j * im)

def kernel_seconds(cycles: int, clock_hz: int = CLOCK_HZ) -> float:
    return cycles / clock_hz


