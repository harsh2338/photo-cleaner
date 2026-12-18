import onnx, sys
m = onnx.load(sys.argv[1])
print([ (i.name, [d.dim_value or d.dim_param for d in i.type.tensor_type.shape.dim]) for i in m.graph.input])
print([ (o.name, [d.dim_value or d.dim_param for d in o.type.tensor_type.shape.dim]) for o in m.graph.output])
print(sorted({n.op_type for n in m.graph.node}))
