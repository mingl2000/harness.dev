namespace TaskApp.Core;

/// <summary>
/// A single task. Pure data and validation: no file or console access here
/// (all I/O goes through <see cref="TaskStore"/>).
/// </summary>
public sealed record TaskItem
{
    public const int MaxTitleLength = 200;

    public required int Id { get; init; }

    public required string Title { get; init; }

    public Priority Priority { get; init; } = Priority.Medium;

    public bool Done { get; init; }

    public DateTimeOffset CreatedAt { get; init; }

    /// <summary>Trims a title and checks it is non-empty and not too long.</summary>
    /// <exception cref="ArgumentException">The title is empty or longer than <see cref="MaxTitleLength"/>.</exception>
    public static string ValidateTitle(string? title)
    {
        var trimmed = title?.Trim() ?? string.Empty;
        if (trimmed.Length == 0)
        {
            throw new ArgumentException("Title must not be empty.", nameof(title));
        }

        if (trimmed.Length > MaxTitleLength)
        {
            throw new ArgumentException($"Title must be at most {MaxTitleLength} characters.", nameof(title));
        }

        return trimmed;
    }

    /// <summary>Parses "low", "medium" or "high" (any case).</summary>
    public static bool TryParsePriority(string? value, out Priority priority) =>
        Enum.TryParse(value, ignoreCase: true, out priority)
        && Enum.IsDefined(priority)
        && !int.TryParse(value, out _);
}
