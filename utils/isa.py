# i.e. the instruction set architecture, for dictating chunking and bit streams
from __future__ import annotations
from dataclasses import dataclass, field
import numpy as np

FRAC = 14 # 14 fraction bits from signed 16 bit int
ONE = 1 << FRAC
MAXQ = 10 # max qubits
MAX_WORDS = 512 # mem depth
MAX_MATRICES = 128 

def quantize(u) -> tuple[int, ...]:
    u = np.asarray(u, dtype = complex).ravel()
    v = np.column_stack([u.real, u.imag]).ravel() # n x 2 matrix, with real in first col and imaginary in 2nd
    return tuple(int(x) for x in np.clip(np.rint(v * ONE), -32768, 32767)) # clip 16 bit

def dequantize(m) -> np.ndarray: 
    v = np.asarray(m, dtype = float) / ONE
    return (v[0::2] + 1j * v[1::2]).reshape(2, 2)


