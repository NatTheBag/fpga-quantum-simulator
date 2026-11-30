from __future__ import annotations
import numpy as np
from qiskit import transpile
from qiskit.circuit import ControlledGate
from qiskit.quantum_info import Operator

from .isa import Chunk, Gate, quantize, split_program

BASIS = ["u", "cx", "cy", "cz", "ch", "cp", "crx", "cry", "crz"]
_SKIP = {"barrier", "measure", "id", "delay", "save_statevector"}

def unitary_gate(u, target: int, control: int | None = None, name: str = "u") -> Gate:
    u = np.asarray(u, dtype =complex)
    return Gate(target, quantize(u), control, name, u)

def from_circuit(qc, optimization_level: int = 1) -> list[Gate]:
    t = transpile(qc, basis_gates = BASIS, optimization_level = optimization_level)
    gates = []
    for inst in t.data:
        op = inst.operation
        if op.name in _SKIP:
            continue
        qs = [t.find_bit(q).index for q in inst.qubits]
        if op.num_qubits == 1:
            gates.append(unitary_gate(Operator(op).data, qs[0], name = op.name))
        elif isinstance (op, ControlledGate) and op.num_control_qubits == 1 and op.ctrl_stat == 1:
            gates.append(unitary_gate(Operator(op.base_gate).data, qs[1], qs[0], op.name))
    return gates

def compile_circuit(qc, optimization_level: int = 1) -> tuple[list[Gate], list[Chunk]]: 
    gates = from_circuit(qc, optimization_level)
    return gates, split_program(gates)

