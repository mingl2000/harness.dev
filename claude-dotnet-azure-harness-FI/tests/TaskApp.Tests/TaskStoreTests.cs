using TaskApp.Core;

namespace TaskApp.Tests;

public sealed class TaskStoreTests : IDisposable
{
    private readonly TempDb _db = new();

    public void Dispose() => _db.Dispose();

    [Fact]
    public void Load_returns_empty_when_file_is_missing() =>
        Assert.Empty(new TaskStore(_db.DbPath).Load());

    [Fact]
    public void Add_assigns_increasing_ids_and_persists()
    {
        var store = new TaskStore(_db.DbPath);
        store.Add("first");
        var second = store.Add("second", Priority.High);

        Assert.Equal(2, second.Id);
        Assert.Equal(["first", "second"], new TaskStore(_db.DbPath).Load().Select(t => t.Title));
    }

    [Fact]
    public void Add_rejects_empty_title_without_writing()
    {
        var store = new TaskStore(_db.DbPath);
        Assert.Throws<ArgumentException>(() => store.Add("  "));
        Assert.False(File.Exists(_db.DbPath));
    }

    [Fact]
    public void List_orders_by_priority_then_id_and_hides_done()
    {
        var store = new TaskStore(_db.DbPath);
        store.Add("low", Priority.Low);
        store.Add("high", Priority.High);
        store.Add("done", Priority.High);
        store.Complete(3);

        Assert.Equal(["high", "low"], store.List().Select(t => t.Title));
        Assert.Equal(["high", "low", "done"], store.List(includeDone: true).Select(t => t.Title));
    }

    [Fact]
    public void Complete_returns_false_for_unknown_id() =>
        Assert.False(new TaskStore(_db.DbPath).Complete(42));

    [Fact]
    public void Add_records_creation_time_from_the_clock()
    {
        var now = new DateTimeOffset(2026, 1, 2, 3, 4, 5, TimeSpan.Zero);
        var store = new TaskStore(_db.DbPath, new FixedClock(now));
        Assert.Equal(now, store.Add("timed").CreatedAt);
    }

    private sealed class FixedClock(DateTimeOffset now) : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => now;
    }
}
