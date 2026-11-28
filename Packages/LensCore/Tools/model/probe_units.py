"""Try one prediction of a variant under a compute-unit setting (run each in its own process)."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import coremltools as ct, numpy as np
from PIL import Image
from common import WORK
m = ct.models.MLModel(str(WORK / sys.argv[1] / f"{sys.argv[2]}.mlpackage"), compute_units=getattr(ct.ComputeUnit, sys.argv[3]))
e = np.asarray(m.predict({"image": Image.new("RGB", (224, 224), (120, 90, 60))})["embedding"])
print(sys.argv[1:], "ok", e.shape, float(np.linalg.norm(e)))
