package se.butlery.app

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.util.Log

/**
 * A link tapped in another app (Messenger, a mail app) is started inside that
 * app's task. Aimed at MainActivity, it opened a second Butlery there, so the
 * user saw Butlery inside Messenger and another Butlery in Recents.
 *
 * This activity takes the link instead and hands it to MainActivity as a
 * NEW_TASK launch, the way [ShareReceiverActivity] does for shares (BUT-2469):
 * it reaches the running app through onNewIntent, where app_links reads it,
 * or starts the app once in its own task. Only the link itself is copied, onto
 * an explicit intent for our own activity: the link comes from any app.
 */
class LinkReceiverActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            try {
                forward(intent)?.let { startActivity(it) }
            } catch (e: Exception) {
                Log.w("LinkReceiver", "Could not hand the link on", e)
            }
        }
        finish()
    }

    private fun forward(source: Intent?): Intent? {
        if (source?.action != Intent.ACTION_VIEW) return null
        val link = source.data ?: return null
        return Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .setData(link)
            // CLEAR_TOP with SINGLE_TOP reaches the running MainActivity even
            // when another activity, such as the camera, sits above it.
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
    }
}
