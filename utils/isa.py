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

@dataclass (frozen = True)
class Gate: 
    target: int
    matrix: tuple[int, ...]
    control: int 
    name: str = "u"
    exact: np.ndarray | None = field(default=None, compare=False, hash = False, repr=False)

    def word(self, index: int) -> int:
        if not 0 <= index < MAX_MATRICES:
            raise ValueError("matrix index out of range") 
        if self.control is None:
            ctl = 0
        else: 0x10 | self.control
        return (index << 9) | (ctl << 4) | (self.target & 0xF)

    def __str__(self) -> str:
        if self.control is not None: 
            c = f" ctl={self.control}"
        else: c = ""
        return f"{self.name}(q{self.target}{c})"
    
@dataclass
class Chunk: 
    matrices: list[tuple[int, ...]] 
    words: list[int]

# basically the above classes dictate tx and rx format, as well as compile format
def decode(word: int) -> tuple[int, int | None, int]:
    return word & 0xF, (word >>4) & 0xF if (word >> 8) & 1 else None, word >> 9

def split_program(gates: list[Gate], max_words: int = MAX_WORDS, max_matrices: int = MAX_MATRICES) -> list[Chunk]:
    chunks: list[Chunk] = []
    table: dict[tuple[int, ...], int] = {}
    words: list[int] = []
    for g in gates: 
        if g.matrix not in table and len(table) == max_matrices or len(words) == max_words: 
            chunks.append(Chunk(list(table), words))
            table, words = {}, []
            words.append(g.word(table.setdefault(g.matrix, len(table))))
        if words or not chunks: 
            chunks.append(Chunk(list(table), words))
        return chunks
