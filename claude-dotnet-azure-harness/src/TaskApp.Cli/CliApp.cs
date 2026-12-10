using TaskApp.Core;

namespace TaskApp.Cli;

/// <summary>
/// Command-line front end. Takes its writers as parameters so tests can run it in-process.
/// Exit codes: 0 success, 1 task not found, 2 usage or validation error.
/// </summary>
internal static class CliApp
{
    public const int Ok = 0;
    public const int NotFound = 1;
    public const int UsageError = 2;

    private const string Usage = """
        Usage: taskapp [--db <path>] <command>

        Commands:
          add <title> [-p low|medium|high]   Add a task (default priority: medium)
          list [--all]                       List open tasks (--all includes done ones)
          done <id>                          Mark a task done
        """;

    public static int Run(string[] args, TextWriter stdout, TextWriter stderr)
    {
        var rest = new List<string>(args);
        var dbPath = TakeOption(rest, "--db") ?? TaskStore.DefaultPath();
        if (rest.Count == 0 || rest[0] is "-h" or "--help")
        {
            stdout.WriteLine(Usage);
            return rest.Count == 0 ? UsageError : Ok;
        }

        var store = new TaskStore(dbPath);
        var command = rest[0];
        rest.RemoveAt(0);
        try
        {
            return command switch
            {
                "add" => Add(store, rest, stdout, stderr),
                "list" => List(store, rest, stdout),
                "done" => Done(store, rest, stdout, stderr),
                _ => Fail(stderr, $"Unknown command '{command}'.\n{Usage}"),
            };
        }
        catch (ArgumentException ex)
        {
            return Fail(stderr, ex.Message);
        }
    }

    private static int Add(TaskStore store, List<string> args, TextWriter stdout, TextWriter stderr)
    {
        var priorityText = TakeOption(args, "-p") ?? TakeOption(args, "--priority") ?? "medium";
        if (!TaskItem.TryParsePriority(priorityText, out var priority))
        {
            return Fail(stderr, $"Unknown priority '{priorityText}'. Use low, medium or high.");
        }

        if (args.Count != 1)
        {
            return Fail(stderr, "add takes exactly one title. Quote titles with spaces.");
        }

        var task = store.Add(args[0], priority);
        stdout.WriteLine($"Added #{task.Id}: {task.Title}");
        return Ok;
    }

    private static int List(TaskStore store, List<string> args, TextWriter stdout)
    {
        var all = args.Remove("--all");
        foreach (var task in store.List(includeDone: all))
        {
            var mark = task.Done ? "x" : " ";
            stdout.WriteLine($"[{mark}] #{task.Id} {task.Priority.ToString().ToLowerInvariant(),-6} {task.Title}");
        }

        return Ok;
    }

    private static int Done(TaskStore store, List<string> args, TextWriter stdout, TextWriter stderr)
    {
        if (args.Count != 1 || !int.TryParse(args[0], out var id))
        {
            return Fail(stderr, "done takes one numeric task id.");
        }

        if (!store.Complete(id))
        {
            stderr.WriteLine($"No task with id {id}.");
            return NotFound;
        }

        stdout.WriteLine($"Completed #{id}");
        return Ok;
    }

    private static string? TakeOption(List<string> args, string name)
    {
        var index = args.IndexOf(name);
        if (index < 0 || index == args.Count - 1)
        {
            return null;
        }

        var value = args[index + 1];
        args.RemoveRange(index, 2);
        return value;
    }

    private static int Fail(TextWriter stderr, string message)
    {
        stderr.WriteLine(message);
        return UsageError;
    }
}
