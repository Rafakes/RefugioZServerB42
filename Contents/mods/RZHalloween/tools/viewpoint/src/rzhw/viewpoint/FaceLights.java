package rzhw.viewpoint;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.ArrayList;
import me.zed_0xff.zombie_buddy.Exposer;
import zombie.characters.IsoGameCharacter;
import zombie.core.skinnedmodel.model.Model;
import zombie.iso.Vector2;
import zombie.iso.Vector3;

/** Optional Viewpoint adapter. No renderer classes are linked at load time. */
@Exposer.LuaClass(name="RZHWViewpointLights")
public final class FaceLights {
    private static final ArrayList<IsoGameCharacter> pending=new ArrayList<>();
    private static volatile IsoGameCharacter[] players=new IsoGameCharacter[0];
    private static volatile long published;
    private static volatile boolean hooked, healthy=true;
    private static Access access;
    private FaceLights() {}
    public static boolean available() {
        if(!healthy || !hooked || access==null) return false;
        try { return access.viewEnabled.getBoolean(null); }
        catch(ReflectiveOperationException failure) { return false; }
    }
    public static void begin() { pending.clear(); }
    public static void add(IsoGameCharacter player) {
        if(player!=null && pending.size()<64 && !pending.contains(player)) pending.add(player);
    }
    public static void commit() {
        players=pending.toArray(new IsoGameCharacter[0]);
        published=System.nanoTime(); pending.clear();
    }
    public static void clear() { players=new IsoGameCharacter[0]; pending.clear(); published=0; }
    public static void append(Object frame) {
        if(!healthy) return;
        try {
            if(access==null) access=new Access(frame);
            Access a=access;
            Object scene=a.scene.get(frame);
            float[] data=(float[])a.lights.get(scene);
            int count=a.count.getInt(scene);
            if(count<0 || count>data.length/FaceLightMath.STRIDE) throw new IllegalStateException("light layout");
            if(!hooked) {
                hooked=true;
                System.out.println("[RZHW] Viewpoint pumpkin face lights active");
            }
            if(!available()) return; // Isometric uses the vanilla lamp, even after a 3D snapshot.
            if(System.nanoTime()-published>1_000_000_000L) return;
            float cx=a.camX.getFloat(frame), cy=a.camY.getFloat(frame), cz=a.camZ.getFloat(frame);
            Object relief=a.relief.get(scene);
            Vector3 head=new Vector3();
            for(IsoGameCharacter player:players) {
                if(count>=data.length/FaceLightMath.STRIDE) break;
                if(player.isDead() || player.getCurrentSquare()==null) continue;
                float wx=player.getX(), wy=player.getY();
                float height=player.getZ()*FaceLightMath.LEVEL_HEIGHT+(player.isSneaking()?1.0f:1.38f);
                if(player.hasAnimationPlayer() && player.getAnimationPlayer().isReady()) {
                    int index=player.getAnimationPlayer().getSkinningBoneIndex("Bip01_Head",-1);
                    if(index>=0) {
                        Model.boneToWorldCoords(player,index,head);
                        wx=head.x; wy=head.y;
                        height=head.z*FaceLightMath.LEVEL_HEIGHT+0.04f;
                    }
                }
                Vector2 forward=player.getForwardDirection();
                wx+=forward.x*0.18f; wy+=forward.y*0.18f;
                float lift=relief==null ? 0 : ((Number)a.lift.invoke(relief,(double)wx,(double)wy)).floatValue();
                FaceLightMath.point(data,count++,wx,wy,height,cx,cy,cz,lift,player.getCurrentSquare().isOutside());
            }
            a.count.setInt(scene,count);
        } catch(ReflectiveOperationException | RuntimeException | LinkageError failure) {
            healthy=false; hooked=false; clear();
            System.out.println("[RZHW] Viewpoint face lights unavailable; using vanilla light: "+failure);
        }
    }
    private static final class Access {
        final Field scene,lights,count,camX,camY,camZ,relief,viewEnabled;
        final Method lift;
        Access(Object frame) throws ReflectiveOperationException {
            Class<?> type=frame.getClass();
            viewEnabled=Class.forName("viewpoint.core.View",false,type.getClassLoader()).getField("enabled");
            scene=type.getField("scene"); camX=type.getField("camX");
            camY=type.getField("camY"); camZ=type.getField("camZ");
            Class<?> data=scene.getType();
            lights=data.getField("lights"); count=data.getField("lightCount");
            relief=data.getField("relief");
            lift=relief.getType().getMethod("scene",double.class,double.class);
        }
    }
}
