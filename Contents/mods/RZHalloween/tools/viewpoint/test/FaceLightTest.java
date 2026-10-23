import rzhw.viewpoint.FaceLightMath;

public final class FaceLightTest {
    static void near(float a,float b) { if(Math.abs(a-b)>0.0001f) throw new AssertionError(a+" != "+b); }
    public static void main(String[] args) throws Exception {
        float[] data=new float[36]; data[0]=99;
        FaceLightMath.point(data,1,10.18f,20,1.42f,10,20,0,.15f,false);
        near(data[0],99); near(data[12],-.18f); near(data[13],1.57f);
        near(data[15],3); near(data[22],1.42f); near(data[23],0);
        near(data[20],0); near(data[19],1);
        FaceLightMath.point(data,1,10,20,FaceLightMath.LEVEL_HEIGHT+1.0f,10,20,1,0,true);
        near(data[13],1); near(data[22],1); near(data[23],1); near(data[20],1);
        ClassLoader loader=FaceLightTest.class.getClassLoader();
        java.lang.reflect.Field enabled=Class.forName("viewpoint.core.View",false,loader).getField("enabled");
        if(enabled.getType()!=boolean.class || !java.lang.reflect.Modifier.isStatic(enabled.getModifiers()))
            throw new AssertionError("Viewpoint camera-mode contract");
        Class<?> frame=Class.forName("viewpoint.core.Frame",false,loader);
        Class<?> scene=frame.getField("scene").getType();
        for(String name:new String[]{"camX","camY","camZ"})
            if(frame.getField(name).getType()!=float.class) throw new AssertionError(name);
        if(scene.getField("lights").getType()!=float[].class || scene.getField("lightCount").getType()!=int.class)
            throw new AssertionError("unsupported light buffer");
        scene.getField("relief").getType().getMethod("scene",double.class,double.class);
        Class.forName("viewpoint.light.Headlights",false,loader).getMethod("snapshot",frame,
            Class.forName("zombie.iso.IsoCell",false,loader),Class.forName("zombie.characters.IsoGameCharacter",false,loader));
        System.out.println("PASS: face height, camera-relative coordinates, upper floor, relief, indoor flag, buffer preservation and installed Viewpoint contract");
    }
}
