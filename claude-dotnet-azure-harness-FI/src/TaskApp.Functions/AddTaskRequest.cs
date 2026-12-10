namespace TaskApp.Functions;

/// <summary>Body of <c>POST /api/tasks</c>. Priority is "low", "medium" (default) or "high".</summary>
public sealed record AddTaskRequest(string? Title, string? Priority);
