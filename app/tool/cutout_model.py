"""Makes the model for cut-outs on Windows from isnet-general-use.onnx (DIS, Apache-2.0,
https://github.com/xuebinqin/DIS, as exported by rembg): each weight in one byte, and
only the first output. It calculates as before; the bytes become numbers again as it loads.
Usage: small.py <from> <to>"""
import collections
import sys

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper

model = onnx.load(sys.argv[1])
g = model.graph
print(collections.Counter(n.op_type for n in g.node))
del g.output[1:]
# What only the other outputs needed.
needed, kept = {g.output[0].name}, []
for n in reversed(g.node):
    if needed & set(n.output):
        kept.append(n)
        needed |= set(n.input)
del g.node[:]
g.node.extend(reversed(kept))
weights = [w for w in g.initializer if w.name in needed]
del g.initializer[:]
del g.value_info[:]
extra = []
for w in weights:
    a = numpy_helper.to_array(w)
    if a.dtype != np.float32 or a.size < 1024:
        g.initializer.append(w)
        continue
    axes = tuple(range(1, a.ndim))
    low, high = a.min(axes, keepdims=True), a.max(axes, keepdims=True)
    step = np.maximum((high - low) / 255, 1e-12).astype(np.float32)
    g.initializer.extend(
        [
            numpy_helper.from_array(np.round((a - low) / step).astype(np.uint8), w.name + "_b"),
            numpy_helper.from_array(step, w.name + "_s"),
            numpy_helper.from_array(low.astype(np.float32), w.name + "_l"),
        ]
    )
    extra += [
        helper.make_node("Cast", [w.name + "_b"], [w.name + "_f"], to=TensorProto.FLOAT),
        helper.make_node("Mul", [w.name + "_f", w.name + "_s"], [w.name + "_m"]),
        helper.make_node("Add", [w.name + "_m", w.name + "_l"], [w.name]),
    ]
# Until 13 a Resize had to be told of a part, even when it uses none.
g.initializer.append(helper.make_tensor("no_part", TensorProto.FLOAT, [0], []))
for n in g.node:
    if n.op_type == "Resize" and not n.input[1]:
        n.input[1] = "no_part"
    if n.op_type == "Resize" and len(n.input) == 4 and not n.input[2]:
        n.input[2] = "no_part"
nodes = extra + list(g.node)
del g.node[:]
g.node.extend(nodes)
# Windows 10 knows the operators up to 11. These haven't changed since.
fine = {"Conv", "Relu", "BatchNormalization", "MaxPool", "Concat", "Resize", "Sigmoid", "Add", "Mul", "Cast", "Constant", "Shape", "Slice", "Gather"}
assert {n.op_type for n in g.node} <= fine, {n.op_type for n in g.node} - fine
del model.opset_import[:]
model.opset_import.append(helper.make_opsetid("", 11))
model.ir_version = 6
onnx.checker.check_model(model, full_check=True)
onnx.save(model, sys.argv[2])
