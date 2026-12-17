package com.ryanheise.audioservice;

import android.support.v4.media.session.MediaSessionCompat;

/**
 * Puente pequeño para el widget de PodCarp: dice si el servicio de audio está vivo
 * y da su sesión multimedia. Está en este paquete porque AudioService.instance
 * solo es visible desde aquí.
 */
public final class PodcarpBridge {
    private PodcarpBridge() {}

    public static boolean isRunning() {
        return AudioService.instance != null && AudioService.instance.getSessionToken() != null;
    }

    public static MediaSessionCompat.Token token() {
        return AudioService.instance == null ? null : AudioService.instance.getSessionToken();
    }
}
