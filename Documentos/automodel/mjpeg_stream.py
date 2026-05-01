#!/usr/bin/env python3
"""
Stream MJPEG de un topic ROS Image via HTTP.
Abrir en navegador: http://<ip-jetson>:8080/
"""
import sys
import threading
from http.server import HTTPServer, BaseHTTPRequestHandler

import rospy
from sensor_msgs.msg import Image
from cv_bridge import CvBridge
import cv2

PORT = 8080
TOPIC = "/camera/color/image_raw"

bridge = CvBridge()
latest_jpeg = b""
lock = threading.Lock()


def image_callback(msg):
    global latest_jpeg
    try:
        frame = bridge.imgmsg_to_cv2(msg, desired_encoding="bgr8")
        ok, buf = cv2.imencode(".jpg", frame, [cv2.IMWRITE_JPEG_QUALITY, 80])
        if ok:
            with lock:
                latest_jpeg = buf.tobytes()
    except Exception as e:
        rospy.logwarn_throttle(5, "image_callback: %s", e)


class MjpegHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/stream":
            self._stream()
        else:
            self._index()

    def _index(self):
        body = (
            "<html><body>"
            "<h2>MJPEG Stream</h2>"
            "<img src='/stream' />"
            "</body></html>"
        ).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _stream(self):
        self.send_response(200)
        self.send_header(
            "Content-Type", "multipart/x-mixed-replace; boundary=frame"
        )
        self.end_headers()
        try:
            while not rospy.is_shutdown():
                with lock:
                    frame = latest_jpeg
                if not frame:
                    continue
                header = (
                    b"--frame\r\n"
                    b"Content-Type: image/jpeg\r\n"
                    b"Content-Length: " + str(len(frame)).encode() + b"\r\n\r\n"
                )
                self.wfile.write(header + frame + b"\r\n")
        except (BrokenPipeError, ConnectionResetError):
            pass

    def log_message(self, fmt, *args):
        pass


def main():
    topic = rospy.get_param("~topic", TOPIC)
    port = int(rospy.get_param("~port", PORT))

    rospy.init_node("mjpeg_stream", anonymous=True)
    rospy.Subscriber(topic, Image, image_callback, queue_size=1, buff_size=2**24)

    rospy.loginfo("Suscrito a: %s", topic)
    rospy.loginfo("Stream en:  http://0.0.0.0:%d/", port)

    server = HTTPServer(("0.0.0.0", port), MjpegHandler)
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()

    rospy.spin()
    server.shutdown()


if __name__ == "__main__":
    main()
