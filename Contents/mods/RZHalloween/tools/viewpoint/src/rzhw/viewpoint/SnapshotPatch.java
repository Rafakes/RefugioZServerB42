package rzhw.viewpoint;

import me.zed_0xff.zombie_buddy.Patch;

@Patch(className="viewpoint.light.Headlights",methodName="snapshot")
public final class SnapshotPatch {
    @Patch.OnExit
    public static void exit(@Patch.Argument(0) Object frame) { FaceLights.append(frame); }
}
