using TaskApp.Cli;

namespace TaskApp.Tests;

public sealed class CliTests : IDisposable
{
    private readonly TempDb _db = new();

    public void Dispose() => _db.Dispose();

    private (int Code, string Out, string Err) Run(params string[] args)
    {
        using var stdout = new StringWriter();
        using var stderr = new StringWriter();
        var code = CliApp.Run(["--db", _db.DbPath, .. args], stdout, stderr);
        return (code, stdout.ToString(), stderr.ToString());
    }

    [Fact]
    public void Add_then_list_shows_the_task()
    {
        Assert.Equal(CliApp.Ok, Run("add", "write tests", "-p", "high").Code);
        var (code, output, _) = Run("list");
        Assert.Equal(CliApp.Ok, code);
        Assert.Contains("#1 high   write tests", output);
    }

    [Fact]
    public void Add_with_unknown_priority_is_a_usage_error()
    {
        var (code, _, err) = Run("add", "x", "-p", "urgent");
        Assert.Equal(CliApp.UsageError, code);
        Assert.Contains("Unknown priority", err);
    }

    [Fact]
    public void Add_with_empty_title_is_a_usage_error() =>
        Assert.Equal(CliApp.UsageError, Run("add", "   ").Code);

    [Fact]
    public void Done_marks_task_and_hides_it_from_list()
    {
        Run("add", "finish me");
        Assert.Equal(CliApp.Ok, Run("done", "1").Code);
        Assert.DoesNotContain("finish me", Run("list").Out);
        Assert.Contains("[x] #1", Run("list", "--all").Out);
    }

    [Fact]
    public void Done_with_unknown_id_returns_not_found() =>
        Assert.Equal(CliApp.NotFound, Run("done", "99").Code);

    [Fact]
    public void Unknown_command_is_a_usage_error() =>
        Assert.Equal(CliApp.UsageError, Run("frobnicate").Code);
}
