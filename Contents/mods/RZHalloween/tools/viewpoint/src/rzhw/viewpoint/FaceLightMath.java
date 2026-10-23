package rzhw.viewpoint;

import java.util.Arrays;

public final class FaceLightMath {
    public static final float LEVEL_HEIGHT = 2.4494896f;
    public static final int STRIDE = 12;
    private FaceLightMath() {}
    public static void point(float[] out, int slot, float wx, float wy, float height,
                             float camX, float camY, float camZ, float lift, boolean outside) {
        int at=slot*STRIDE;
        Arrays.fill(out,at,at+STRIDE,0);
        out[at]=-(wx-camX);
        out[at+1]=height-camZ*LEVEL_HEIGHT+lift;
        out[at+2]=-(wy-camY);
        out[at+3]=3f;
        out[at+4]=0.85f; out[at+5]=0.32f; out[at+6]=0.055f;
        out[at+7]=1f;
        out[at+8]=outside ? 1f : 0f;
        int level=(int)Math.floor(height/LEVEL_HEIGHT);
        out[at+10]=height-level*LEVEL_HEIGHT;
        out[at+11]=level;
    }
}
