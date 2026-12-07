package de.meineinkauf.mein_einkauf

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.net.NetworkCapabilities
import android.net.RouteInfo
import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.InetAddress

/**
 * Kleine Brücke zum System ohne zusätzliche Plugins (Gegenstück:
 * lib/platform/system.dart).
 */
class MainActivity : FlutterActivity() {
    /** Einladung, mit der die App geöffnet wurde und die Dart noch abholt. */
    private var pendingLink: String? = null

    private fun keepLink(intent: Intent?) {
        val data = intent?.data ?: return
        if (intent.action == Intent.ACTION_VIEW && data.scheme == "meineinkauf") {
            pendingLink = data.toString()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        keepLink(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        keepLink(intent)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mein_einkauf/system")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Einladungslink einmalig abholen (Start und Rückkehr).
                    "takeLink" -> {
                        result.success(pendingLink)
                        pendingLink = null
                    }
                    // Material You: Akzentfarbe des Systems (Android 12+).
                    "accentColor" -> result.success(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            getColor(android.R.color.system_accent1_500)
                        } else {
                            null
                        }
                    )
                    // Einkaufsmodus: Bildschirm anlassen.
                    "keepScreenOn" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    // Läuft der Verkehr zur Server-Adresse durch einen VPN?
                    "routesViaVpn" -> result.success(
                        routesViaVpn(call.arguments as? String ?: "")
                    )
                    // Link im Browser öffnen (z. B. Datenschutzhinweise).
                    "openUrl" -> {
                        val url = call.arguments as? String ?: ""
                        if (url.startsWith("https://") || url.startsWith("http://")) {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                            } catch (_: ActivityNotFoundException) {
                                // Kein Browser installiert: nichts tun.
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Nur das aktive Netz dieser App zählt: Ist die App vom VPN ausgenommen,
     * ist es nicht der Tunnel. Dann entscheidet die genaueste Route zum
     * Host – bei Split-Tunnel oder „lokale Adressen ausnehmen“ zeigt sie am
     * Tunnel vorbei (fehlt oder ist ab Android 10 vom Typ THROW).
     */
    private fun routesViaVpn(host: String): Boolean {
        // Nur IPv4-Literale, damit hier nie eine DNS-Abfrage passiert.
        if (!IPV4.matches(host)) return false
        val address = InetAddress.getByName(host) as? Inet4Address ?: return false
        val manager = getSystemService(ConnectivityManager::class.java) ?: return false
        val network = manager.activeNetwork ?: return false
        val capabilities = manager.getNetworkCapabilities(network) ?: return false
        if (!capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return false
        val routes = manager.getLinkProperties(network)?.routes ?: return false
        val best = routes
            .filter { it.destination.address is Inet4Address && it.matches(address) }
            .maxByOrNull { it.destination.prefixLength }
            ?: return false
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            best.type == RouteInfo.RTN_UNICAST
    }

    private companion object {
        val IPV4 = Regex("""^\d{1,3}(\.\d{1,3}){3}$""")
    }
}
