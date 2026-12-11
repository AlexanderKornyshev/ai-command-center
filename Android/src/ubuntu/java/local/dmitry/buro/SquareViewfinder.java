package local.dmitry.buro;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.AttributeSet;
import com.journeyapps.barcodescanner.ViewfinderView;

public final class SquareViewfinder extends ViewfinderView {
    private final Paint outline = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float density;

    public SquareViewfinder(Context context, AttributeSet attrs) {
        super(context, attrs);
        density = getResources().getDisplayMetrics().density;
        outline.setStyle(Paint.Style.STROKE);
        setLaserVisibility(false);
    }

    @Override public void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        if (framingRect == null || resultBitmap != null) return;
        outline.setColor(0xBD071622);
        outline.setStrokeWidth(5 * density);
        canvas.drawRect(framingRect, outline);
        outline.setColor(0xFF52DFEA);
        outline.setStrokeWidth(3 * density);
        canvas.drawRect(framingRect, outline);
    }
}
