#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# camaramercedes.py
# Calibración interactiva de perspectiva y líneas guía para el vehículo Mercedes.
# Ajusta los sliders en tiempo real. Presiona 's' para imprimir los valores finales.

import rospy
import cv2
import numpy as np
import time
from sensor_msgs.msg import Image
from cv_bridge import CvBridge, CvBridgeError

bridge = CvBridge()
latest_frame = None

W, H = 640, 480

# Valores iniciales centrados y simétricos respecto a x=320 en imagen 640x480.
# Ajustar con los sliders hasta que coincidan con el carril real del Mercedes.
DEFAULTS = {
    # Perspectiva (trapecio sobre la carretera) — simétrico alrededor de x=320
    'src_tl_x': 160, 'src_tl_y': 300,   # top-left
    'src_tr_x': 480, 'src_tr_y': 300,   # top-right
    'src_bl_x':   0, 'src_bl_y': 480,   # bottom-left
    'src_br_x': 640, 'src_br_y': 480,   # bottom-right
    # Línea guía derecha (verde) — simétrica respecto a x=320
    'r_x1': 480, 'r_y1': 480,
    'r_x2': 380, 'r_y2': 300,
    # Línea guía izquierda (azul) — simétrica respecto a x=320
    'l_x1': 160, 'l_y1': 480,
    'l_x2': 260, 'l_y2': 300,
}

WIN_ORIG  = "Mercedes - Original"
WIN_BIRD  = "Mercedes - Vista Pajaro"
WIN_PERSP = "Trackbars - Perspectiva"
WIN_LINES = "Trackbars - Lineas Guia"


def nothing(_):
    pass


def create_trackbars():
    cv2.namedWindow(WIN_PERSP, cv2.WINDOW_NORMAL)
    cv2.namedWindow(WIN_LINES, cv2.WINDOW_NORMAL)

    # Perspectiva
    for key in ['src_tl_x', 'src_tr_x', 'src_bl_x', 'src_br_x']:
        cv2.createTrackbar(key, WIN_PERSP, DEFAULTS[key], W, nothing)
    for key in ['src_tl_y', 'src_tr_y', 'src_bl_y', 'src_br_y']:
        cv2.createTrackbar(key, WIN_PERSP, DEFAULTS[key], H, nothing)

    # Líneas guía
    for key in ['r_x1', 'r_x2', 'l_x1', 'l_x2']:
        cv2.createTrackbar(key, WIN_LINES, DEFAULTS[key], W, nothing)
    for key in ['r_y1', 'r_y2', 'l_y1', 'l_y2']:
        cv2.createTrackbar(key, WIN_LINES, DEFAULTS[key], H, nothing)


def get_vals():
    p = {}
    for key in DEFAULTS:
        win = WIN_PERSP if key.startswith('src') else WIN_LINES
        p[key] = cv2.getTrackbarPos(key, win)
    return p


def print_params(p):
    print("\n========== PARÁMETROS MERCEDES (copia esto) ==========")
    print("src_points = np.float32([")
    print(f"    [{p['src_tl_x']}, {p['src_tl_y']}],  # top-left")
    print(f"    [{p['src_tr_x']}, {p['src_tr_y']}],  # top-right")
    print(f"    [{p['src_bl_x']}, {p['src_bl_y']}],  # bottom-left")
    print(f"    [{p['src_br_x']}, {p['src_br_y']}]   # bottom-right")
    print("])")
    print(f"cv2.line(image, ({p['r_x1']},{p['r_y1']}), ({p['r_x2']},{p['r_y2']}), (0,255,0), 8)   # derecha")
    print(f"cv2.line(image, ({p['l_x1']},{p['l_y1']}), ({p['l_x2']},{p['l_y2']}), (255,0,0), 10)  # izquierda")
    print("=======================================================\n")


def image_callback(data):
    global latest_frame
    try:
        latest_frame = bridge.imgmsg_to_cv2(data, desired_encoding="bgr8")
    except CvBridgeError as e:
        rospy.logwarn_throttle(5, f"CvBridgeError: {e}")


def main():
    rospy.init_node("calibracion_mercedes", anonymous=True)
    rospy.Subscriber(
        "/camera/infra1/image_rect_raw", Image, image_callback, queue_size=1
    )

    create_trackbars()
    print("[INFO] Ajusta los sliders para calibrar el Mercedes.")
    print("[INFO]  's' → imprimir parámetros finales")
    print("[INFO]  'q' → salir")

    t0 = time.time()
    fc = 0

    while not rospy.is_shutdown():
        if latest_frame is None:
            cv2.waitKey(100)
            continue

        img = latest_frame.copy()
        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        p = get_vals()

        # ── Líneas guía ────────────────────────────────────────────
        cv2.line(img, (p['r_x1'], p['r_y1']), (p['r_x2'], p['r_y2']), (0, 255, 0), 3)
        cv2.line(img, (p['l_x1'], p['l_y1']), (p['l_x2'], p['l_y2']), (255, 0, 0), 3)

        # ── Trapecio de perspectiva ────────────────────────────────
        tl = (p['src_tl_x'], p['src_tl_y'])
        tr = (p['src_tr_x'], p['src_tr_y'])
        bl = (p['src_bl_x'], p['src_bl_y'])
        br = (p['src_br_x'], p['src_br_y'])

        trap = np.array([tl, tr, br, bl], dtype=np.int32)
        cv2.polylines(img, [trap], True, (0, 255, 255), 2)
        for pt, lbl in zip([tl, tr, bl, br], ['TL', 'TR', 'BL', 'BR']):
            cv2.circle(img, pt, 6, (0, 255, 255), -1)
            cv2.putText(img, lbl, (pt[0] + 6, pt[1] - 6),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.45, (0, 255, 255), 1)

        # ── Bird's eye ────────────────────────────────────────────
        src_np = np.float32([tl, tr, bl, br])
        dst_np = np.float32([[0, 0], [W, 0], [0, H], [W, H]])
        M = cv2.getPerspectiveTransform(src_np, dst_np)
        bird = cv2.warpPerspective(gray, M, (W, H))

        # ── FPS ───────────────────────────────────────────────────
        fc += 1
        fps = fc / (time.time() - t0)
        cv2.putText(img, f"FPS:{fps:.1f}  's'=guardar  'q'=salir",
                    (10, 20), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (255, 255, 255), 1)

        cv2.imshow(WIN_ORIG, img)
        cv2.imshow(WIN_BIRD, bird)

        key = cv2.waitKey(1) & 0xFF
        if key == ord('q'):
            break
        elif key == ord('s'):
            print_params(p)

    cv2.destroyAllWindows()
    rospy.signal_shutdown("Cierre por usuario")


if __name__ == "__main__":
    try:
        main()
    except rospy.ROSInterruptException:
        pass
