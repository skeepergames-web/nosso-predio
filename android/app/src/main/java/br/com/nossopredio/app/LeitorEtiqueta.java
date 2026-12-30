package br.com.nossopredio.app;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Point;
import android.util.Base64;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.google.android.gms.tasks.Task;
import com.google.android.gms.tasks.Tasks;
import com.google.mlkit.vision.barcode.BarcodeScanner;
import com.google.mlkit.vision.barcode.BarcodeScanning;
import com.google.mlkit.vision.barcode.common.Barcode;
import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.Text;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;
import java.util.List;

/** Lê o texto e os códigos de uma imagem. Tudo acontece no próprio celular, e a imagem não é guardada. */
@CapacitorPlugin(name = "LeitorEtiqueta")
public class LeitorEtiqueta extends Plugin {
    private TextRecognizer textos;
    private BarcodeScanner codigos;

    @PluginMethod
    public void ler(PluginCall call) {
        try {
            String s = call.getString("imagem", "");
            byte[] d = Base64.decode(s.substring(s.indexOf(',') + 1), Base64.DEFAULT);
            Bitmap b = BitmapFactory.decodeByteArray(d, 0, d.length);
            if (b == null) { call.reject("Imagem inválida."); return; }
            if (textos == null) {
                textos = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
                codigos = BarcodeScanning.getClient();
            }
            InputImage img = InputImage.fromBitmap(b, 0);
            Task<Text> t = textos.process(img);
            Task<List<Barcode>> c = codigos.process(img);
            Tasks.whenAllComplete(t, c).addOnCompleteListener(x -> {
                JSArray linhas = new JSArray();
                JSArray lidos = new JSArray();
                JSArray pos = new JSArray();
                if (t.isSuccessful()) for (Text.TextBlock bl : t.getResult().getTextBlocks()) for (Text.Line l : bl.getLines()) {
                    linhas.put(l.getText());
                    // cantos: esquerda e direita de cima, e a altura da letra
                    Point[] p = l.getCornerPoints();
                    JSArray q = new JSArray();
                    if (p != null && p.length == 4) { q.put(p[0].x); q.put(p[0].y); q.put(p[1].x); q.put(p[1].y); q.put((int) Math.hypot(p[3].x - p[0].x, p[3].y - p[0].y)); }
                    else { q.put(0); q.put(0); q.put(0); q.put(0); q.put(0); }
                    pos.put(q);
                }
                if (c.isSuccessful()) for (Barcode k : c.getResult()) if (k.getRawValue() != null) lidos.put(k.getRawValue());
                if (!t.isSuccessful() && !c.isSuccessful()) { call.reject("Não consegui ler a imagem."); return; }
                call.resolve(new JSObject().put("linhas", linhas).put("codigos", lidos).put("pos", pos));
            });
        } catch (Exception e) { call.reject("Não consegui ler a imagem."); }
    }

    @Override
    protected void handleOnDestroy() {
        if (textos != null) { textos.close(); codigos.close(); textos = null; codigos = null; }
    }
}
