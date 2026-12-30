package br.com.nossopredio.app;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(LeitorEtiqueta.class);
        super.onCreate(savedInstanceState);
    }
}
