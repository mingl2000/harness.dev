namespace TaskApp.Tests;

/// <summary>
/// A throwaway database path per test. Every test that touches storage uses this, never the
/// real tasks.json. Dispose deletes the folder.
/// </summary>
public sealed class TempDb : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "taskapp-tests-" + Guid.NewGuid().ToString("N"));

    public TempDb() => Directory.CreateDirectory(_dir);

    public string DbPath => Path.Combine(_dir, "tasks.json");

    public void Dispose()
    {
        if (Directory.Exists(_dir))
        {
            Directory.Delete(_dir, recursive: true);
        }
    }
}
