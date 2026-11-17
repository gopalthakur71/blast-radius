import urllib.request
import subprocess
import time

url = "http://localhost:8000/health"


def is_service_healthy(url):
    try:
        response = urllib.request.urlopen(url, timeout=3)
        if response.status == 200:
            return True
        else:
            return False
    except Exception as e:
        print(f"Error checking service health: {e}")
        return False


def restart_service():
    print("Restarting webapp....")
    subprocess.run(["systemctl", "restart", "webapp"])


if is_service_healthy(url):
    print("Webapp is Healthy")
else:
    restart_service()
    time.sleep(5)
    if is_service_healthy(url):
        print("Webapp recovered after restart")
    else:
        print("Webapp still unhealthy after restart")

