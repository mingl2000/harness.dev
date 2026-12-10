using System.Text.Json;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;
using TaskApp.Core;

namespace TaskApp.Functions;

/// <summary>
/// HTTP endpoints for tasks. Each function is a thin adapter: parse and validate the request,
/// call <see cref="TaskStore"/>, map the result to a status code. Business rules stay in Core.
/// </summary>
public sealed partial class TasksFunctions(TaskStore store, ILogger<TasksFunctions> logger)
{
    /// <summary>GET /api/tasks?includeDone=true</summary>
    [Function("ListTasks")]
    public IActionResult List(
        [HttpTrigger(AuthorizationLevel.Function, "get", Route = "tasks")] HttpRequest request)
    {
        ArgumentNullException.ThrowIfNull(request);
        var includeDone = bool.TryParse(request.Query["includeDone"], out var flag) && flag;
        return new OkObjectResult(store.List(includeDone));
    }

    /// <summary>POST /api/tasks with {"title": "...", "priority": "high"}</summary>
    [Function("AddTask")]
    public async Task<IActionResult> AddAsync(
        [HttpTrigger(AuthorizationLevel.Function, "post", Route = "tasks")] HttpRequest request,
        CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (!request.HasJsonContentType())
        {
            return new UnsupportedMediaTypeResult();
        }

        AddTaskRequest? body;
        try
        {
            body = await request.ReadFromJsonAsync<AddTaskRequest>(cancellationToken);
        }
        catch (JsonException)
        {
            return Problem("Body must be JSON like {\"title\": \"Write docs\", \"priority\": \"high\"}.");
        }

        var priority = Priority.Medium;
        if (body?.Priority is { } rawPriority && !TaskItem.TryParsePriority(rawPriority, out priority))
        {
            return Problem("priority must be low, medium or high.");
        }

        try
        {
            var task = store.Add(body?.Title ?? string.Empty, priority);
            LogTaskAdded(logger, task.Id, task.Priority);
            return new CreatedResult($"/api/tasks/{task.Id}", task);
        }
        catch (ArgumentException ex)
        {
            return Problem(ex.Message);
        }
    }

    private static BadRequestObjectResult Problem(string detail) =>
        new(new ProblemDetails { Status = StatusCodes.Status400BadRequest, Title = "Invalid request", Detail = detail });

    [LoggerMessage(Level = LogLevel.Information, Message = "Added task {TaskId} with priority {Priority}")]
    private static partial void LogTaskAdded(ILogger logger, int taskId, Priority priority);
}
