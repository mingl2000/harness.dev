using TaskApp.Core;

namespace TaskApp.Tests;

public class TaskItemTests
{
    [Fact]
    public void ValidateTitle_trims_whitespace() =>
        Assert.Equal("buy milk", TaskItem.ValidateTitle("  buy milk  "));

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData(null)]
    public void ValidateTitle_rejects_empty(string? title) =>
        Assert.Throws<ArgumentException>(() => TaskItem.ValidateTitle(title));

    [Fact]
    public void ValidateTitle_rejects_overlong() =>
        Assert.Throws<ArgumentException>(() => TaskItem.ValidateTitle(new string('a', TaskItem.MaxTitleLength + 1)));

    [Theory]
    [InlineData("low", Priority.Low)]
    [InlineData("HIGH", Priority.High)]
    [InlineData("Medium", Priority.Medium)]
    public void TryParsePriority_accepts_names_in_any_case(string text, Priority expected)
    {
        Assert.True(TaskItem.TryParsePriority(text, out var priority));
        Assert.Equal(expected, priority);
    }

    [Theory]
    [InlineData("urgent")]
    [InlineData("2")]
    [InlineData("")]
    public void TryParsePriority_rejects_unknown_values(string text) =>
        Assert.False(TaskItem.TryParsePriority(text, out _));
}
