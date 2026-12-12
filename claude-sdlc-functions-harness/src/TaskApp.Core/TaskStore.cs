using System.Text.Json;
using System.Text.Json.Serialization;

namespace TaskApp.Core;

/// <summary>Reads and writes tasks as a JSON file. The only class in the app that does file I/O.</summary>
public sealed class TaskStore
{
    /// <summary>Environment variable that overrides the default database path.</summary>
    public const string DbEnvironmentVariable = "TASKAPP_DB";

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Converters = { new JsonStringEnumConverter(JsonNamingPolicy.CamelCase) },
    };

    private readonly TimeProvider _clock;

    public TaskStore(string path, TimeProvider? clock = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(path);
        Path = path;
        _clock = clock ?? TimeProvider.System;
    }

    public string Path { get; }

    /// <summary>TASKAPP_DB if set, otherwise tasks.json in the current directory.</summary>
    public static string DefaultPath() =>
        Environment.GetEnvironmentVariable(DbEnvironmentVariable) is { Length: > 0 } fromEnv
            ? fromEnv
            : System.IO.Path.Combine(Environment.CurrentDirectory, "tasks.json");

    public IReadOnlyList<TaskItem> Load()
    {
        if (!File.Exists(Path))
        {
            return [];
        }

        var json = File.ReadAllText(Path);
        return JsonSerializer.Deserialize<List<TaskItem>>(json, JsonOptions) ?? [];
    }

    public TaskItem Add(string title, Priority priority = Priority.Medium)
    {
        var tasks = Load().ToList();
        var task = new TaskItem
        {
            Id = tasks.Count == 0 ? 1 : tasks.Max(t => t.Id) + 1,
            Title = TaskItem.ValidateTitle(title),
            Priority = priority,
            CreatedAt = _clock.GetUtcNow(),
        };
        tasks.Add(task);
        Save(tasks);
        return task;
    }

    /// <summary>Marks a task done. Returns false when no task has that id.</summary>
    public bool Complete(int id)
    {
        var tasks = Load().ToList();
        var index = tasks.FindIndex(t => t.Id == id);
        if (index < 0)
        {
            return false;
        }

        tasks[index] = tasks[index] with { Done = true };
        Save(tasks);
        return true;
    }

    /// <summary>Open tasks first, then by priority (high first), then by id.</summary>
    public IReadOnlyList<TaskItem> List(bool includeDone = false) =>
        Load()
            .Where(t => includeDone || !t.Done)
            .OrderBy(t => t.Done)
            .ThenByDescending(t => t.Priority)
            .ThenBy(t => t.Id)
            .ToList();

    private void Save(List<TaskItem> tasks)
    {
        var directory = System.IO.Path.GetDirectoryName(System.IO.Path.GetFullPath(Path));
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        // Write to a temp file and move it into place so a crash never leaves half a file.
        var temp = Path + ".tmp";
        File.WriteAllText(temp, JsonSerializer.Serialize(tasks, JsonOptions));
        File.Move(temp, Path, overwrite: true);
    }
}
