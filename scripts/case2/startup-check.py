"""Exercise the real business JAR while required Config Server import is unavailable."""
import json
import os
from pathlib import Path
import subprocess
import sys

root = Path(sys.argv[1])
url = sys.argv[2]
evidence = Path(sys.argv[3])
java = Path(os.environ["JAVA_HOME"]) / "bin/java"
command = [str(java), "-jar", str(root / "apps/demo-app/build/libs/production-config-demo.jar"),
           "--spring.profiles.active=prod", "--server.port=0", "--LAB_CONFIG_URL=" + url]
with (evidence / "cold-start-outage.log").open("w") as log:
    result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=25)
text = (evidence / "cold-start-outage.log").read_text()
assert result.returncode != 0, "Required import unexpectedly started"
assert "ConfigClientFailFastException" in text or "ConfigDataResourceNotFoundException" in text, text[-1000:]
(evidence / "cold-start-outage.json").write_text(json.dumps({
    "status": "PASS", "exitCode": result.returncode, "requiredImport": True
}))
