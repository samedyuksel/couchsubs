// SPDX-License-Identifier: AGPL-3.0-only

using System.Text.Json;

namespace CouchSubs.Core.Tests;

/// <summary>
/// Oyunun dili İngilizce değilken İngilizceye özgü okuma kuralları (harf onarımı, "bozuk okuma" bekletmesi ve atması,
/// okunurluk) uygulanmaz: Fransızca "rien" "men" oluyor, Japonca "うん。" atılıyor, aksanlı her satır 0,8 sn bekliyordu.
/// Satırlar ortak deneme dosyasından (core/Tests/CouchSubsCoreTests/Fixtures/source-language.json; Mac
/// SourceLanguageTests.swift ve Android SourceLanguageTest.kt aynı dosyayı okur).
/// </summary>
public class SourceLanguageTests
{
    private sealed record Line(string Language, string Source, string Asked);

    private static JsonDocument Vectors() => JsonDocument.Parse(File.ReadAllText(PackFixtures.Path("source-language.json")));

    private static List<Line> Lines()
    {
        using var fixture = Vectors();
        return [.. fixture.RootElement.GetProperty("lines").EnumerateArray().Select(line => new Line(
            line.GetProperty("language").GetString()!, line.GetProperty("source").GetString()!, line.GetProperty("asked").GetString()!))];
    }

    [Fact]
    public void EnglishRulesDoNotTouchOtherLanguages()
    {
        var lines = Lines();
        Assert.Equal(["de", "es", "fr", "ja"], lines.Select(line => line.Language).Distinct().Order());
        foreach (var line in lines) Assert.Equal(line.Source, OcrLetters.Repair(line.Source, english: false));
        Assert.Equal("Je ne vois men.", OcrLetters.Repair("Je ne vois rien."));

        using var fixture = Vectors();
        var french = Pipeline("fr", new LanguageReader(), new LanguageTranslator(), () => 0);
        var english = Pipeline("en", new LanguageReader(), new LanguageTranslator(), () => 0);
        foreach (var line in lines) Assert.False(french.LooksMisread(line.Source), line.Source);
        foreach (var text in fixture.RootElement.GetProperty("misread").EnumerateArray().Select(value => value.GetString()!))
        {
            Assert.True(english.LooksMisread(text), text);
            Assert.False(french.LooksMisread(text), text);
        }
    }

    /// <summary>Tek başına gelen satır hatta bozulmadan, kaybolmadan ve bozuk okuma beklemesi (0,8 sn) olmadan çevirmene gider.</summary>
    [Fact]
    public async Task LinesReachTheTranslatorUnchangedAndInTime()
    {
        foreach (var line in Lines())
        {
            var (asked, wait) = await Requested([line.Source], line.Language, frames: 8, step: 100);
            Assert.True(asked.SequenceEqual([line.Asked]), $"{line.Source} → {string.Join(" | ", asked)}");
            Assert.True(wait <= 500, $"{line.Source}: {wait} ms");
        }
    }

    /// <summary>Hızlı konuşmada (satır başına 0,6 sn) hiçbir satır, yerine yenisi gelince atılmaz.</summary>
    [Fact]
    public async Task QuickLinesAreNotLost()
    {
        foreach (var group in Lines().GroupBy(line => line.Language))
        {
            var (asked, _) = await Requested([.. group.Select(line => line.Source)], group.Key, frames: 3, step: 200);
            foreach (var line in group) Assert.True(asked.Any(text => text.Contains(line.Asked)), $"{group.Key}: {line.Source}");
        }
    }

    /// <summary>İngilizce oyunda onarım sürer (varsayılan dil de İngilizcedir).</summary>
    [Fact]
    public async Task EnglishIsStillRepaired()
    {
        using var fixture = Vectors();
        foreach (var line in fixture.RootElement.GetProperty("english").EnumerateArray())
        {
            foreach (var language in new[] { "en", null })
            {
                var (asked, _) = await Requested([line.GetProperty("source").GetString()!], language, frames: 12, step: 100);
                Assert.Equal([line.GetProperty("asked").GetString()!], asked);
            }
        }
    }

    /// <summary>Ekran yazısında kısa sözcük "anlamsız kırıntı" (StrayWord, İngilizce sözcük listesi) sayılıp çevrilmeden kalmaz.</summary>
    [Theory]
    [InlineData("fr", 1)]
    [InlineData("en", 0)]
    public async Task ShortScreenTextIsTranslatedInOtherLanguages(string language, int requests)
    {
        var reader = new LanguageReader { Reading = new Reading([new TextLine("Clés", new TextBox(0.1, 0.2, 0.9, 0.3))]) };
        var translator = new LanguageTranslator();
        var watcher = new RegionWatcher(reader, translator, new Regions(), sourceLanguage: language);
        for (var i = 0; i < 2; i++) await watcher.PassAsync(Frame.Blank(320, 180), [new WatchedArea("q", "Quest", ExtraAreaPreset.Quest.Region())]);
        Assert.Equal(Enumerable.Repeat("Clés", requests), translator.Requested);
    }

    private sealed class Regions : IRegionSender
    {
        public void SendRegion(string id, string text, TextBox? box, double? lineHeight = null) { }
        public void ClearRegions() { }
    }

    private static SubtitlePipeline Pipeline(string? language, ITextReader reader, ITextTranslator translator, Func<long> clock)
    {
        var pipeline = language is null
            ? new SubtitlePipeline(reader, translator, new FakeSender(), clock: clock)
            : new SubtitlePipeline(reader, translator, new FakeSender(), clock: clock, sourceLanguage: language);
        pipeline.HoldWithoutPacks = true;
        return pipeline;
    }

    /// <summary>Çevirmene giden yazılar ve ilk isteğe kadar geçen süre (ms).</summary>
    private static async Task<(List<string> Asked, long? Wait)> Requested(string[] lines, string? language, int frames, int step)
    {
        long time = 1000;
        long? first = null;
        var reader = new LanguageReader();
        var translator = new LanguageTranslator();
        var pipeline = Pipeline(language, reader, translator, () => time);
        foreach (var text in lines.Append(""))
        {
            var width = Math.Min(0.6, 0.012 * text.Length);
            reader.Reading = text.Length == 0 ? Reading.Empty
                : new Reading([new TextLine(text, new TextBox(0.5 - width / 2, 0.45, 0.5 + width / 2, 0.75)) { Confidence = 0.95 }]);
            for (var i = 0; i < (text.Length == 0 ? 6 : frames); i++)
            {
                await pipeline.ProcessAsync(Frame.Blank(64, 64), new CropRegion());
                await pipeline.WaitForTranslationsAsync();
                if (first is null && translator.Requested.Count > 0) first = time - 1000;
                time += step;
            }
        }
        return (translator.Requested, first);
    }

    private sealed class LanguageReader : ITextReader
    {
        public Reading Reading { get; set; } = Reading.Empty;
        public string Read(Frame image) => Reading.Text;
        public Reading ReadLines(Frame image, bool deep) => Reading;
    }

    /// <summary>Kaynağa benzeyen çeviri "zaten hedef dilde" sayılıp elenmesin.</summary>
    private sealed class LanguageTranslator : ITextTranslator
    {
        public List<string> Requested { get; } = [];
        public Task<string> TranslateAsync(string text, CancellationToken cancellationToken = default)
        {
            lock (Requested) Requested.Add(text);
            return Task.FromResult("<" + new string([.. text.Reverse()]) + ">");
        }
    }
}
