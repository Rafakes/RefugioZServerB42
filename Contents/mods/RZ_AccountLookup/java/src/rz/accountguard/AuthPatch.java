package rz.accountguard;

import io.pzstorm.storm.core.StormClassTransformer;
import java.sql.Connection;
import net.bytebuddy.asm.Advice;
import net.bytebuddy.dynamic.ClassFileLocator;
import net.bytebuddy.dynamic.DynamicType;
import net.bytebuddy.matcher.ElementMatchers;
import net.bytebuddy.pool.TypePool;
import zombie.network.ServerWorldDatabase;

/**
 * Patch em {@code ServerWorldDatabase.authClient(user, password, ip, steamId, authType)}: depois do
 * vanilla decidir, {@link Guard#afterAuth} pode aceitar senha errada (SteamID igual ao da conta) ou
 * recusar uma conta nova (SteamID ja tem conta de jogador).
 */
public final class AuthPatch extends StormClassTransformer {

    public AuthPatch() {
        super("zombie.network.ServerWorldDatabase");
    }

    @Override
    public DynamicType.Builder<Object> dynamicType(
            ClassFileLocator locator, TypePool typePool, DynamicType.Builder<Object> builder) {
        return builder.visit(
                Advice.to(AuthAdvice.class)
                        .on(
                                ElementMatchers.named("authClient")
                                        .and(ElementMatchers.takesArguments(5))
                                        .and(ElementMatchers.takesArgument(0, String.class))));
    }

    public static final class AuthAdvice {
        @Advice.OnMethodExit
        public static void exit(
                @Advice.Argument(0) String username,
                @Advice.Argument(1) String password,
                @Advice.Argument(3) long steamId,
                @Advice.Argument(4) int authType,
                @Advice.FieldValue("conn") Connection conn,
                @Advice.Return ServerWorldDatabase.LogonResult result) {
            Guard.afterAuth(conn, username, password, steamId, authType, result);
        }
    }
}
