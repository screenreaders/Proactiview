package pl.screenreaders.metawearables

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import com.meta.wearable.dat.core.Wearables
import com.meta.wearable.dat.core.types.Permission
import com.meta.wearable.dat.core.types.PermissionStatus

/** Small host-independent activity that lets an app request the Meta camera grant. */
class MetaCameraPermissionActivity : ComponentActivity() {
    private val requestCamera = registerForActivityResult(Wearables.RequestPermissionContract()) { result ->
        val granted = result.getOrDefault(PermissionStatus.Denied) == PermissionStatus.Granted
        setResult(if (granted) RESULT_OK else RESULT_CANCELED)
        finish()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) return
        requestCamera.launch(Permission.CAMERA)
    }
}
