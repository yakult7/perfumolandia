package com.perfumolandia.app;

import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.webkit.WebView;

import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(ScreenSharePlugin.class);
        registerPlugin(PushPlugin.class);
        registerPlugin(CallPlugin.class);
        super.onCreate(savedInstanceState);
        // fora da tela o Android derruba a prioridade do WebView e pode matá-lo: na chamada ele precisa seguir vivo
        WebView wv = getBridge().getWebView();
        if (Build.VERSION.SDK_INT >= 26) wv.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false);
    }

    @Override
    public void onResume() {
        super.onResume();
        CallMessagingService.foreground = true;
    }

    @Override
    public void onPause() {
        CallMessagingService.foreground = false;
        super.onPause();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent); // ligação tocada com o app já aberto em segundo plano
    }
}
