package pl.proactivelive.app;

import android.app.Application;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class ProactiviewApp extends Application {
    final ExecutorService storage = Executors.newSingleThreadExecutor();
    final ExecutorService captures = Executors.newSingleThreadExecutor();
    HistoryStore history;
    private WearablesIntegration wearables;

    public WearablesIntegration wearables() {
        return wearables;
    }

    @Override
    public void onCreate() {
        super.onCreate();
        history = new HistoryStore(this);
        wearables = WearablesIntegrationFactory.create(this);
    }
}
