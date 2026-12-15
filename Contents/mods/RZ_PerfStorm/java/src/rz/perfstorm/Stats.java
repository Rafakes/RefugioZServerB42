package rz.perfstorm;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Contadores por chave com um anel de 60 segundos (1 slot por segundo) e totais desde a ativacao.
 *
 * <p>"valor" e o que a tabela mede: nanossegundos (Lua, LoadGridSquare) ou bytes (comandos,
 * ModData). Cada registro tambem conta 1 chamada/pacote.
 */
public final class Stats {

    public static final int SLOTS = 60;

    /** Ordenacao pedida pelo cliente. */
    public static final int SORT_WINDOW = 1; // valor somado na janela recente

    public static final int SORT_TOTAL = 2; // valor somado desde a ativacao
    public static final int SORT_COUNT = 3; // quantidade de chamadas/pacotes na janela

    public static long nowSec() {
        return System.currentTimeMillis() / 1000L;
    }

    public static final class Entry {
        public final String key;
        /** Colunas de texto (ex.: mod e arquivo:linha; modulo e comando). */
        public final String a;

        public final String b;
        public final String c;

        private final long[] secVal = new long[SLOTS];
        private final int[] secCnt = new int[SLOTS];
        private final long[] secMax = new long[SLOTS];
        private long lastSec = nowSec();
        private long totalVal;
        private long totalCnt;
        private long maxVal;

        Entry(String key, String a, String b, String c) {
            this.key = key;
            this.a = a;
            this.b = b;
            this.c = c;
        }

        private void roll(long sec) {
            if (sec <= lastSec) {
                return;
            }
            long d = Math.min(sec - lastSec, SLOTS);
            for (long s = 1; s <= d; s++) {
                int i = (int) ((lastSec + s) % SLOTS);
                secVal[i] = 0;
                secCnt[i] = 0;
                secMax[i] = 0;
            }
            lastSec = sec;
        }

        public synchronized void add(long value) {
            long sec = nowSec();
            roll(sec);
            int i = (int) (sec % SLOTS);
            secVal[i] += value;
            secCnt[i]++;
            if (value > secMax[i]) {
                secMax[i] = value;
            }
            totalVal += value;
            totalCnt++;
            if (value > maxVal) {
                maxVal = value;
            }
        }

        /** {valor, quantidade, maior} nos ultimos {@code seconds} segundos (o atual incluso). */
        public synchronized long[] window(int seconds) {
            long sec = nowSec();
            roll(sec);
            int w = Math.max(1, Math.min(seconds, SLOTS));
            long val = 0;
            long cnt = 0;
            long max = 0;
            for (int k = 0; k < w; k++) {
                int i = (int) (((sec - k) % SLOTS + SLOTS) % SLOTS);
                val += secVal[i];
                cnt += secCnt[i];
                if (secMax[i] > max) {
                    max = secMax[i];
                }
            }
            return new long[] {val, cnt, max};
        }

        public static final int HIST_VAL = 0;
        public static final int HIST_CNT = 1;
        public static final int HIST_MAX = 2;

        /** Por segundo nos ultimos 60 s, do mais antigo ao atual: soma, quantidade ou maior. */
        public synchronized long[] history(int kind) {
            long sec = nowSec();
            roll(sec);
            long[] out = new long[SLOTS];
            for (int k = 0; k < SLOTS; k++) {
                int i = (int) (((sec - (SLOTS - 1) + k) % SLOTS + SLOTS) % SLOTS);
                out[k] = kind == HIST_CNT ? secCnt[i] : kind == HIST_MAX ? secMax[i] : secVal[i];
            }
            return out;
        }

        synchronized void reset() {
            java.util.Arrays.fill(secVal, 0);
            java.util.Arrays.fill(secCnt, 0);
            java.util.Arrays.fill(secMax, 0);
            lastSec = nowSec();
            totalVal = 0;
            totalCnt = 0;
            maxVal = 0;
        }

        public synchronized long totalVal() {
            return totalVal;
        }

        public synchronized long totalCnt() {
            return totalCnt;
        }

        public synchronized long maxVal() {
            return maxVal;
        }
    }

    /** Linha pronta para enviar: entrada + numeros da janela. */
    public static final class Row {
        public final Entry e;
        public final long winVal;
        public final long winCnt;
        public final long winMax;

        Row(Entry e, long[] w) {
            this.e = e;
            this.winVal = w[0];
            this.winCnt = w[1];
            this.winMax = w[2];
        }
    }

    private final ConcurrentHashMap<String, Entry> map = new ConcurrentHashMap<>();
    /** Soma de tudo (para o grafico e o cabecalho). */
    public final Entry all = new Entry("*", "", "", "");

    /** Limite de chaves para nao crescer sem fim (ex.: comandos com nome dinamico). */
    private static final int MAX_KEYS = 4000;

    public Entry get(String key, String a, String b, String c) {
        Entry e = map.get(key);
        if (e != null) {
            return e;
        }
        if (map.size() >= MAX_KEYS) {
            return map.computeIfAbsent("~", k -> new Entry("~", "(outros)", "(limite de chaves)", ""));
        }
        return map.computeIfAbsent(key, k -> new Entry(k, a, b, c));
    }

    public void record(String key, String a, String b, String c, long value) {
        get(key, a, b, c).add(value);
        all.add(value);
    }

    public void clear() {
        map.clear();
        all.reset();
    }

    public int size() {
        return map.size();
    }

    /** As {@code limit} maiores entradas na ordem pedida; ignora as que zeraram na janela. */
    public List<Row> top(int sort, int windowSec, int limit, String filterPrefix) {
        List<Row> rows = new ArrayList<>(map.size());
        for (Entry e : map.values()) {
            if (filterPrefix != null && !e.key.startsWith(filterPrefix)) {
                continue;
            }
            Row r = new Row(e, e.window(windowSec));
            if (sort != SORT_TOTAL && r.winCnt == 0) {
                continue;
            }
            rows.add(r);
        }
        Comparator<Row> cmp;
        if (sort == SORT_TOTAL) {
            cmp = Comparator.comparingLong((Row r) -> r.e.totalVal()).reversed();
        } else if (sort == SORT_COUNT) {
            cmp = Comparator.comparingLong((Row r) -> r.winCnt).reversed();
        } else {
            cmp = Comparator.comparingLong((Row r) -> r.winVal).reversed();
        }
        rows.sort(cmp);
        if (rows.size() > limit) {
            return new ArrayList<>(rows.subList(0, limit));
        }
        return rows;
    }
}
