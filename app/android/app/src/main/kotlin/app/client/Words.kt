package app.client

import android.content.Context
import java.util.Locale

/** What Android shows for the app, in its language: chosen in the settings (lib/words/language.dart), or the device's. */
object Words {
    private val french = mapOf(
        "Agents" to "Agents",
        "People" to "Gens",
        "Alerts" to "Alertes",
        "Updates" to "Mises à jour",
        "Calls" to "Appels",
        "Call in progress" to "Appel en cours",
        "You" to "Toi",
        "Reply" to "Répondre",
        "Message" to "Message",
        "Mark as read" to "Marquer comme lu",
        "Could not be sent: %s" to "Envoi impossible : %s",
        "Not sent yet. Dispatch keeps trying." to "Pas encore envoyé. Dispatch continue d’essayer.",
        "Not sent yet" to "Pas encore envoyé",
        "Not sent" to "Non envoyé",
        "Connect Tailscale and open Dispatch to send your message." to "Connecte Tailscale et ouvre Dispatch pour envoyer ton message.",
        "Open Dispatch to send your message." to "Ouvre Dispatch pour envoyer ton message.",
        "Open Dispatch to check that this was sent: %s" to "Ouvre Dispatch pour vérifier que ceci est parti : %s",
        "New message" to "Nouveau message",
        "Sent a file" to "A envoyé un fichier",
        "📞 Missed call" to "📞 Appel manqué",
        "Incoming call" to "Appel entrant",
        "Decline" to "Refuser",
        "Answer" to "Décrocher",
        "Hang up" to "Raccrocher",
        "On a call" to "En appel",
        "Dispatch %s is ready" to "Dispatch %s est prête",
        "Tap to install it" to "Touche pour l’installer",
        "Android did not install the update (%s)" to "Android n’a pas installé la mise à jour (%s)",
    )

    /** All else that comes from the server is somebody's own words. */
    val fromServer = setOf("New message", "Sent a file")

    fun tr(context: Context, english: String, vararg parts: Any): String {
        val chosen = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).getString("flutter.language", null)
        val text = if ((chosen ?: Locale.getDefault().language) == "fr") french[english] ?: english else english
        return if (parts.isEmpty()) text else text.format(*parts)
    }
}
