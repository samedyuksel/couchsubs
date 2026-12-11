// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Kartın açıklama satırı solundaki harita yazısıyla tek satır okununca (<see cref="MissionCard.Clipped"/>, CS-J2BUG2).
/// Ortak deneme dosyası core/Tests/CouchSubsCoreTests/Fixtures/mission-card-clip.json (Mac MissionCardClipTests.swift ve
/// Android MissionCardClipTest.kt aynı dosyayı okur).
/// </summary>
public class MissionCardClipTests
{
    private static TextBox Box(JsonElement b)
    {
        var v = b.EnumerateArray().Select(item => item.GetDouble()).ToArray();
        return new TextBox(v[0], v[1], v[2], v[3]);
    }

    [Fact]
    public void SharedVectors()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("mission-card-clip.json")));
        foreach (var vector in fixture.RootElement.GetProperty("cases").EnumerateArray())
        {
            var name = vector.GetProperty("name").GetString()!;
            List<TextLine> lines = [.. vector.GetProperty("lines").EnumerateArray().Select(line => new TextLine(
                line.GetProperty("text").GetString()!, Box(line.GetProperty("box")),
                Words: line.TryGetProperty("words", out var words)
                    ? [.. words.EnumerateArray().Select(word => new TextWord(word.GetProperty("text").GetString()!, Box(word.GetProperty("box"))))]
                    : null))];
            var cards = MissionCard.Find(lines);
            Assert.True(cards.Count == 1, name);
            var card = cards[0];
            Assert.Equal(vector.GetProperty("title").GetString(), string.Join(' ', card.Title.Select(i => lines[i].Text)));
            var groups = MissionCard.Groups(card, lines);
            Assert.True(groups.Count == 2, name);
            Assert.Equal(vector.GetProperty("body").GetString(), string.Join(' ', groups[1].Paragraphs));
            Assert.True(groups[1].Box.Left >= vector.GetProperty("bodyLeft").GetDouble(), name);
            var trace = MissionCard.Trace(lines, cards, groups) ?? "";
            Assert.DoesNotContain("- \"VCI guarded", trace);
        }
    }

    [Fact]
    public void ClipNeedsAlignedRemainder()
    {
        var line = new TextLine("VCI Little Haiti", new TextBox(0.49, 0.53, 0.64, 0.552), Words:
        [
            new TextWord("VCI", new TextBox(0.49, 0.53, 0.52, 0.552)),
            new TextWord("Little", new TextBox(0.524, 0.53, 0.566, 0.552)),
            new TextWord("Haiti", new TextBox(0.572, 0.53, 0.64, 0.552)),
        ]);
        Assert.Null(MissionCard.Clipped(line, 0.548, 0.011));
        Assert.Equal("Little Haiti", MissionCard.Clipped(line, 0.524, 0.011)?.Text);
    }
}
