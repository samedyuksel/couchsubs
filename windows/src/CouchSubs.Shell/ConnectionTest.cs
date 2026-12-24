// SPDX-License-Identifier: AGPL-3.0-only

namespace CouchSubs.Shell;

/// <summary>Bağlantı Testi'ndeki bir satırın sonucu: henüz denenmedi, deneniyor, oldu ya da olmadı.</summary>
public enum TestPhase { Waiting, Running, Passed, Failed }

/// <param name="Reason">Olmadıysa kullanıcıya yazılan neden.</param>
public readonly record struct TestOutcome(TestPhase Phase, string? Reason = null)
{
    public static readonly TestOutcome Waiting = new(TestPhase.Waiting);
    public static readonly TestOutcome Running = new(TestPhase.Running);
    public static readonly TestOutcome Passed = new(TestPhase.Passed);

    /// <summary>Neden yoksa oldu, varsa olmadı.</summary>
    public static TestOutcome Of(string? problem) => problem is null ? Passed : new(TestPhase.Failed, problem);

    /// <summary>Deneme bitti mi (oldu ya da olmadı).</summary>
    public bool Tried => Phase is TestPhase.Passed or TestPhase.Failed;
}

/// <summary>Satırın çizimi: tik, sırası gelen (vurgulu) ya da sıradaki.</summary>
public enum TestMark { Done, Current, Todo }

/// <summary>
/// Kurulumun son adımındaki "Bağlantı Testi" (Mac CouchSubsCore/ConnectionTest ile aynı): görüntünün kaynağı, çeviri ve
/// altyazının göründüğü yer. Tikler eskiden kayda bakıyordu (PS5 kayıtlı, motor seçili) ve hiçbir şey denenmeden yeşildi;
/// artık her satır kendi denemesinin sonucunu gösterir. Kayıtlı ama denenmemiş olan bekler.
/// </summary>
public sealed record ConnectionTest
{
    public TestOutcome Picture { get; init; } = TestOutcome.Waiting;
    public TestOutcome Translation { get; init; } = TestOutcome.Waiting;
    public TestOutcome Subtitle { get; init; } = TestOutcome.Waiting;

    /// <summary>Satırların işaretleri: yalnız başarılı deneme tik alır; başarılı olmayan ilk satır vurgulanır.</summary>
    public IReadOnlyList<TestMark> Marks
    {
        get
        {
            TestOutcome[] outcomes = [Picture, Translation, Subtitle];
            var first = Array.FindIndex(outcomes, outcome => outcome.Phase != TestPhase.Passed);
            return [.. outcomes.Select((outcome, index) =>
                outcome.Phase == TestPhase.Passed ? TestMark.Done : index == first ? TestMark.Current : TestMark.Todo)];
        }
    }
}
