"""Convert only Google's pinned Face Mesh V2 graph to Core ML. No training.
With Python 3.12, pip install coremltools==9.0 tflite==2.18.0 numpy==2.3.5.
Pass the path to face_landmarker.task as the only argument. Not needed to build.
"""
from pathlib import Path
import sys, zipfile, hashlib
import tflite as t
import numpy as np
import coremltools as ct
from coremltools.converters.mil import Builder as mb

raw = zipfile.ZipFile(sys.argv[1]).read("face_landmarks_detector.tflite")
assert hashlib.sha256(raw).hexdigest() == "c7d54204ce0448474c7f3fa9af494787c0965cbdd6f20fc72867e43046bd43d5"
m = t.Model.GetRootAsModel(raw,0)
g = m.Subgraphs(0)
ops = {v:k for k,v in vars(t.BuiltinOperator).items() if k[0]!='_'}

def const(i):
    x = g.Tensors(i)
    dtype = {t.TensorType.FLOAT16:np.float16, t.TensorType.FLOAT32:np.float32,
             t.TensorType.INT32:np.int32}[x.Type()]
    return np.frombuffer(m.Buffers(x.Buffer()).DataAsNumpy(),dtype).reshape(x.ShapeAsNumpy())

def options(op, cls):
    obj = cls()
    raw = op.BuiltinOptions()
    obj.Init(raw.Bytes, raw.Pos)
    assert obj.FusedActivationFunction() == t.ActivationFunctionType.NONE
    return dict(strides=[obj.StrideH(), obj.StrideW()],
                pad_type="same" if obj.Padding() == t.Padding.SAME else "valid")

@mb.program(input_specs=[mb.TensorSpec(shape=(1,3,256,256))], opset_version=ct.target.macOS14)
def mesh(image):
    # Keep tensors in NCHW throughout. The original input uses RGB in [0,1].
    values = {g.Inputs(0):image}
    for i in range(g.OperatorsLength()):
        op = g.Operators(i)
        kind = ops[m.OperatorCodes(op.OpcodeIndex()).BuiltinCode()]
        a = op.InputsAsNumpy()
        y = op.Outputs(0)
        if kind == 'DEQUANTIZE':
            values[y] = const(a[0]).astype(np.float32)
            continue
        x = values[a[0]]
        if kind == "CONV_2D":
            values[y] = mb.conv(x=x,weight=values[a[1]].transpose(0,3,1,2),bias=values[a[2]],**options(op,t.Conv2DOptions))
        elif kind == "DEPTHWISE_CONV_2D":
            w = values[a[1]].transpose(3,0,1,2)
            values[y] = mb.conv(x=x,weight=w,bias=values[a[2]],groups=w.shape[0],**options(op,t.DepthwiseConv2DOptions))
        elif kind == "PRELU":
            values[y] = mb.prelu(x=x,alpha=values[a[1]].ravel())
        elif kind == "MAX_POOL_2D":
            values[y] = mb.max_pool(x=x,kernel_sizes=[2,2],**options(op,t.Pool2DOptions))
        elif kind == "ADD":
            values[y] = mb.add(x=x,y=values[a[1]])
        elif kind == "PAD":
            padding = const(a[1])[[0,3,1,2]].reshape(-1)
            values[y] = mb.pad(x=x,pad=padding)
        elif kind == "LOGISTIC":
            values[y] = mb.sigmoid(x=x)
        elif kind == "RESHAPE":
            values[y] = mb.reshape(x=x,shape=const(a[1]))
        else:
            raise ValueError(kind)
        orig = g.Tensors(y).ShapeAsNumpy()
        if len(orig)==4:
            assert tuple(values[y].shape) == tuple(orig[[0,3,1,2]])
    landmarks = mb.reshape(x=values[g.Outputs(0)],shape=[1434],name='points')
    confidence = mb.sigmoid(x=mb.reshape(x=values[g.Outputs(1)],shape=[1]),name='face')
    return landmarks, confidence

model = ct.convert(mesh, inputs=[ct.ImageType(name="image", shape=(1,3,256,256), scale=1/255)],
                   outputs=[ct.TensorType(name='points',dtype=np.float32),ct.TensorType(name='face',dtype=np.float32)],
                   minimum_deployment_target=ct.target.macOS14, compute_precision=ct.precision.FLOAT16)
model.author = 'Google MediaPipe (Core ML conversion for Kerlip)'
model.license = 'Apache-2.0'
model.short_description = 'MediaPipe Face Mesh V2. RGB 256x256, 478 XYZ landmarks and face probability.'
model.save(str(Path(__file__).resolve().parents[1]/'Model'/'Mesh.mlpackage'))
