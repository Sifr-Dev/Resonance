package io.resonance.observability

import android.app.Application
import android.content.Context
import androidx.datastore.preferences.preferencesDataStore
import androidx.room.Room
import io.resonance.observability.data.HistoryRepository
import io.resonance.observability.data.ResonanceDatabase
import io.resonance.observability.data.SettingsRepository
import io.resonance.observability.export.MeasurementExporter
import io.resonance.observability.probe.networkProbe

private val Context.settingsStore by preferencesDataStore(name = "resonance_settings")

class ResonanceApplication : Application() {
    val database: ResonanceDatabase by lazy {
        Room.databaseBuilder(this, ResonanceDatabase::class.java, "resonance.db")
            .addMigrations(ResonanceDatabase.MIGRATION_1_2)
            .build()
    }
    val history: HistoryRepository by lazy { HistoryRepository(database.measurements()) }
    val settings: SettingsRepository by lazy { SettingsRepository(settingsStore) }
    val exporter: MeasurementExporter by lazy { MeasurementExporter(BuildConfig.VERSION_NAME) }
    val probe by lazy { networkProbe() }
}
