package com.cachebrands.pixelhunt;

import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

@CapacitorPlugin(name = "CloudBridge")
public class CloudBridgePlugin extends Plugin {
    private static final String BACKUP_FILENAME = "pixelhunt_save_backup.json";

    private File getBackupFile() {
        return new File(getContext().getFilesDir(), BACKUP_FILENAME);
    }

    @PluginMethod
    public void readBackup(PluginCall call) {
        try {
            File file = getBackupFile();
            JSObject ret = new JSObject();
            if (!file.exists() || !file.isFile()) {
                ret.put("raw", JSObject.NULL);
                call.resolve(ret);
                return;
            }
            try (FileInputStream fis = new FileInputStream(file);
                 ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
                byte[] buf = new byte[4096];
                int n;
                while ((n = fis.read(buf)) > 0) {
                    bos.write(buf, 0, n);
                }
                ret.put("raw", new String(bos.toByteArray(), StandardCharsets.UTF_8));
            }
            call.resolve(ret);
        } catch (Exception e) {
            call.reject("Failed to read backup: " + e.getMessage(), e);
        }
    }

    @PluginMethod
    public void writeBackup(PluginCall call) {
        String raw = call.getString("raw");
        if (raw == null) {
            call.reject("Missing raw payload");
            return;
        }
        try {
            File dest = getBackupFile();
            File tmp = new File(getContext().getFilesDir(), BACKUP_FILENAME + ".tmp");
            byte[] bytes = raw.getBytes(StandardCharsets.UTF_8);
            try (FileOutputStream fos = new FileOutputStream(tmp)) {
                fos.write(bytes);
                fos.getFD().sync();
            }
            if (!tmp.renameTo(dest)) {
                try (FileOutputStream fos = new FileOutputStream(dest)) {
                    fos.write(bytes);
                    fos.getFD().sync();
                }
                // Clean up temp file if rename failed
                //noinspection ResultOfMethodCallIgnored
                tmp.delete();
            }
            JSObject ret = new JSObject();
            ret.put("ok", true);
            call.resolve(ret);
        } catch (Exception e) {
            call.reject("Failed to write backup: " + e.getMessage(), e);
        }
    }

    @PluginMethod
    public void openAuthUrl(PluginCall call) {
        String url = call.getString("url");
        if (url == null || url.trim().isEmpty()) {
            call.reject("Missing auth url");
            return;
        }
        Uri uri = Uri.parse(url);
        // Launch in Chrome Custom Tab / external system browser (never an embedded WebView).
        Intent customTab = new Intent(Intent.ACTION_VIEW, uri);
        customTab.addCategory(Intent.CATEGORY_BROWSABLE);
        Bundle extras = new Bundle();
        extras.putBinder("android.support.customtabs.extra.SESSION", null);
        customTab.putExtras(extras);
        customTab.putExtra("android.support.customtabs.extra.TOOLBAR_COLOR", 0xFF0D1B2A);
        customTab.putExtra("android.support.customtabs.extra.TITLE_VISIBILITY", 1);

        try {
            if (getActivity() != null) {
                getActivity().startActivity(customTab);
            } else {
                customTab.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                getContext().startActivity(customTab);
            }
            JSObject ret = new JSObject();
            ret.put("launched", true);
            call.resolve(ret);
        } catch (ActivityNotFoundException e) {
            Intent fallback = new Intent(Intent.ACTION_VIEW, uri);
            fallback.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            try {
                getContext().startActivity(fallback);
                JSObject ret = new JSObject();
                ret.put("launched", true);
                call.resolve(ret);
            } catch (Exception ex) {
                call.reject("No browser available to open sign-in page", ex);
            }
        } catch (Exception e) {
            call.reject("Failed to open auth URL: " + e.getMessage(), e);
        }
    }

    @PluginMethod
    public void signInWithApple(PluginCall call) {
        call.reject("Sign in with Apple is only available on iOS");
    }
}
