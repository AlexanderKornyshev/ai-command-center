package local.dmitry.buro;

import android.content.Context;
import android.graphics.Rect;
import android.util.AttributeSet;
import com.journeyapps.barcodescanner.BarcodeView;

public final class SquareBarcodeView extends BarcodeView {
    public SquareBarcodeView(Context context, AttributeSet attrs) {
        super(context, attrs);
    }

    @Override protected Rect calculateFramingRect(Rect container, Rect surface) {
        // ZXing maps this rectangle into camera coordinates for the decoder.
        Rect frame = super.calculateFramingRect(container, surface);
        int side = Math.min(frame.width(), frame.height());
        int left = frame.left + (frame.width() - side) / 2;
        int top = frame.top + (frame.height() - side) / 2;
        return new Rect(left, top, left + side, top + side);
    }
}
