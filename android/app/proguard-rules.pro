# WorkManager's Room 2.6 runtime constructs this generated database by reflection.
# The bundled class-only rule does not keep the no-arg constructor on R8 9.
-keepclassmembers class androidx.work.impl.WorkDatabase_Impl {
    public <init>();
}
