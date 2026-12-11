// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Harita açıkken kartın başlıksız okunan açıklaması görevdir (<see cref="ScreenTextKinds.IsMapCardText"/>, CS-8H8GWC).
/// Ortak deneme dosyası core/Tests/CouchSubsCoreTests/Fixtures/map-card-kind.json (Mac MapCardKindTests.swift ve Android
/// MapCardKindTest.kt aynı dosyayı okur).
/// </summary>
public class MapCardKindTests
{
    [Fact]
    public void SharedVectors()
    {
        using var fixture = JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("map-card-kind.json")));
        // Görev fiilleri dört platformda aynı liste (CS-J2BUG2).
        Assert.True(ScreenTextKinds.ObjectiveVerbs.SetEquals(
            fixture.RootElement.GetProperty("objectiveVerbs").EnumerateArray().Select(item => item.GetString()!)));
        foreach (var vector in fixture.RootElement.GetProperty("cases").EnumerateArray())
        {
            List<string> paragraphs = [.. vector.GetProperty("paragraphs").EnumerateArray().Select(item => item.GetString()!)];
            var b = vector.GetProperty("box").EnumerateArray().Select(v => v.GetDouble()).ToArray();
            var expected = Enum.Parse<ScreenTextKind>(vector.GetProperty("expected").GetString()!, ignoreCase: true);
            var actual = ScreenTextKinds.Of(paragraphs, new TextBox(b[0], b[1], b[2], b[3]), vector.GetProperty("map").GetBoolean());
            Assert.True(expected == actual, $"{vector.GetProperty("name").GetString()}: {expected} != {actual}");
        }
    }
}
