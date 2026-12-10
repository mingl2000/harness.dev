using System.Text;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Logging.Abstractions;
using TaskApp.Core;
using TaskApp.Functions;

namespace TaskApp.Tests;

/// <summary>
/// Function endpoints are plain methods: call them with a DefaultHttpContext request and assert
/// on the IActionResult. No Functions host, no Azure, no network.
/// </summary>
public sealed class TasksFunctionsTests : IDisposable
{
    private readonly TempDb _db = new();
    private readonly TaskStore _store;
    private readonly TasksFunctions _functions;

    public TasksFunctionsTests()
    {
        _store = new TaskStore(_db.DbPath);
        _functions = new TasksFunctions(_store, NullLogger<TasksFunctions>.Instance);
    }

    public void Dispose() => _db.Dispose();

    private static HttpRequest JsonRequest(string body, string contentType = "application/json")
    {
        var context = new DefaultHttpContext();
        context.Request.Method = HttpMethods.Post;
        context.Request.ContentType = contentType;
        context.Request.Body = new MemoryStream(Encoding.UTF8.GetBytes(body));
        return context.Request;
    }

    [Fact]
    public async Task Add_creates_task_and_returns_201()
    {
        var result = await _functions.AddAsync(JsonRequest("""{"title":"Ship it","priority":"high"}"""), TestContext.Current.CancellationToken);

        var created = Assert.IsType<CreatedResult>(result);
        var task = Assert.IsType<TaskItem>(created.Value);
        Assert.Equal(("Ship it", Priority.High), (task.Title, task.Priority));
        Assert.Equal("/api/tasks/1", created.Location);
        Assert.Single(_store.Load());
    }

    [Theory]
    [InlineData("""{"title":"   "}""")]
    [InlineData("""{"title":"x","priority":"urgent"}""")]
    [InlineData("not json")]
    public async Task Add_rejects_invalid_body_with_400_and_writes_nothing(string body)
    {
        var result = await _functions.AddAsync(JsonRequest(body), TestContext.Current.CancellationToken);

        var bad = Assert.IsType<BadRequestObjectResult>(result);
        Assert.IsType<ProblemDetails>(bad.Value);
        Assert.Empty(_store.Load());
    }

    [Fact]
    public async Task Add_requires_json_content_type() =>
        Assert.IsType<UnsupportedMediaTypeResult>(
            await _functions.AddAsync(JsonRequest("title=x", "text/plain"), TestContext.Current.CancellationToken));

    [Fact]
    public void List_hides_done_tasks_unless_asked()
    {
        _store.Add("open");
        _store.Add("finished");
        _store.Complete(2);
        var context = new DefaultHttpContext();

        var open = Assert.IsType<OkObjectResult>(_functions.List(context.Request));
        Assert.Equal(["open"], Assert.IsAssignableFrom<IEnumerable<TaskItem>>(open.Value).Select(t => t.Title));

        context.Request.QueryString = new QueryString("?includeDone=true");
        var all = Assert.IsType<OkObjectResult>(_functions.List(context.Request));
        Assert.Equal(2, Assert.IsAssignableFrom<IEnumerable<TaskItem>>(all.Value).Count());
    }

    [Fact]
    public void Health_returns_ok() =>
        Assert.IsType<OkObjectResult>(HealthFunction.Run(new DefaultHttpContext().Request));
}
