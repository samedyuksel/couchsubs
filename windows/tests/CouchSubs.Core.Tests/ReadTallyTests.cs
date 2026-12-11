// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;
using CouchSubs.Core;
using Xunit;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Otomatik alanın "yazı okunmadı" ret satırı (<see cref="ReadTally"/>, #1774): okunan satır sayısı, her süzgecin attığı
/// satır ve ilk iki atılan satır; aynı alan + aynı sayılar 15 sn'de bir. Ortak deneme dosyası
/// core/Tests/CouchSubsCoreTests/Fixtures/read-tally.json (Mac ReadTallyTests.swift ve Android ReadTallyTest.kt aynı
/// dosyayı okur).
/// </summary>
public class ReadTallyTests
{
    private static JsonElement Vectors() =>
        JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("read-tally.json"))).RootElement;

    [Fact]
    public void SharedSummaries()
    {
        foreach (var vector in Vectors().GetProperty("summaries").EnumerateArray())
        {
            var tally = new ReadTally(vector.GetProperty("read").GetInt32());
            foreach (var drop in vector.GetProperty("drops").EnumerateArray())
                tally.Drop(drop.GetProperty("filter").GetString()!, drop.GetProperty("text").GetString()!);
            Assert.Equal(vector.GetProperty("expected").GetString(), tally.Summary);
        }
    }

    [Fact]
    public void SharedThrottle()
    {
        var log = new ReadTally.Log();
        foreach (var e in Vectors().GetProperty("throttle").EnumerateArray())
            Assert.Equal(e.GetProperty("due").GetBoolean(),
                         log.Due(e.GetProperty("area").GetString()!, e.GetProperty("counts").GetString()!, e.GetProperty("at").GetInt64()));
    }

    /// <summary>Bütün satırları süzgeçlerde atılan otomatik alan: anahtar boş, döküm hangi süzgecin attığını söyler.</summary>
    [Fact]
    public void CandidateCountsWhatTheFiltersDropped()
    {
        var reading = new Reading([
            new TextLine("--", new TextBox(0.1, 0.1, 0.2, 0.15)),
            new TextLine("12:00 pm", new TextBox(0.1, 0.3, 0.3, 0.35)),
        ]);
        var candidate = RegionWatcher.MakeCandidate(reading, new CropRegion(0.2, 0.8, 0.2, 0.8), auto: true);
        Assert.Empty(candidate.Key);
        Assert.Equal(2, candidate.Tally.Read);
        Assert.StartsWith("okunan 2: ", candidate.Tally.Summary);
    }
}
