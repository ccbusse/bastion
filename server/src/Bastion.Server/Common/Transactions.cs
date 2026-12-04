using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Storage;

namespace Bastion.Server.Common;

public static class DbTransactions
{
    /// <summary>
    /// Öffnet eine Transaktion. Läuft bereits eine (die Transaktion der Anfrage, siehe <see cref="RequestTransactionFilter"/>),
    /// entsteht stattdessen ein Sicherungspunkt darin: Commit gibt ihn frei, Rollback oder Dispose ohne Commit setzt nur
    /// die Änderungen seit dem Sicherungspunkt zurück. So behält jeder Block sein bisheriges Verhalten, und die
    /// Anfrage-Transaktion entscheidet am Ende über alles zusammen mit dem Audit-Eintrag.
    /// </summary>
    public static async Task<IDbContextTransaction> BeginOrJoinTransactionAsync(this DatabaseFacade database, CancellationToken ct = default)
    {
        if (database.CurrentTransaction is not { } outer) return await database.BeginTransactionAsync(ct);
        var name = "sp_" + Guid.NewGuid().ToString("N");
        await outer.CreateSavepointAsync(name, ct);
        return new SavepointTransaction(outer, name);
    }
}

/// <summary>Sicherungspunkt in einer laufenden Transaktion, der sich wie eine eigene Transaktion verwenden lässt.</summary>
internal sealed class SavepointTransaction(IDbContextTransaction outer, string name) : IDbContextTransaction
{
    private bool done;

    public Guid TransactionId => outer.TransactionId;

    public void Commit()
    {
        outer.ReleaseSavepoint(name);
        done = true;
    }

    public async Task CommitAsync(CancellationToken ct = default)
    {
        await outer.ReleaseSavepointAsync(name, ct);
        done = true;
    }

    public void Rollback()
    {
        outer.RollbackToSavepoint(name);
        done = true;
    }

    public async Task RollbackAsync(CancellationToken ct = default)
    {
        await outer.RollbackToSavepointAsync(name, ct);
        done = true;
    }

    public void Dispose()
    {
        if (!done) Rollback();
    }

    public async ValueTask DisposeAsync()
    {
        if (!done) await RollbackAsync();
    }
}
