package com.perfumolandia.app;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Build;

import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

/** Liga/desliga o serviço da chamada e avisa o app quando a pessoa toca em "Sair da chamada" na notificação. */
@CapacitorPlugin(name = "CallKeep")
public class CallPlugin extends Plugin {
    private BroadcastReceiver receiver;

    @Override
    public void load() {
        receiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context c, Intent i) {
                notifyListeners("hangup", new JSObject());
            }
        };
        IntentFilter f = new IntentFilter(CallService.ACTION_HANGUP);
        if (Build.VERSION.SDK_INT >= 33) getContext().registerReceiver(receiver, f, Context.RECEIVER_NOT_EXPORTED);
        else getContext().registerReceiver(receiver, f);
    }

    @PluginMethod
    public void start(PluginCall call) {
        CallService.start(getContext(), call.getString("title", "Chamada"));
        call.resolve();
    }

    @PluginMethod
    public void stop(PluginCall call) {
        CallService.stop(getContext());
        call.resolve();
    }

    @Override
    protected void handleOnDestroy() {
        CallService.stop(getContext());
        try { getContext().unregisterReceiver(receiver); } catch (Exception ignored) { }
    }
}
