import onnx, sys
from onnx import helper, TensorProto
src, dst = sys.argv[1], sys.argv[2]
m = onnx.load(src)
g = m.graph
idx = helper.make_tensor('cls_index', TensorProto.INT64, [], [0])
g.initializer.append(idx)
g.node.append(helper.make_node('Gather', ['last_hidden_state', 'cls_index'], ['embedding'], axis=1))
del g.output[:]
g.output.append(helper.make_tensor_value_info('embedding', TensorProto.FLOAT, ['batch_size', 384]))
onnx.checker.check_model(m)
onnx.save(m, dst)
print('saved', dst)
