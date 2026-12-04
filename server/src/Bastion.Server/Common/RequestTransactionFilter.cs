using Bastion.Server.Data;
using Bastion.Server.Services;
using Microsoft.AspNetCore.Mvc.Filters;

namespace Bastion.Server.Common;

/// <summary>
/// Jede ändernde Anfrage (alles außer GET, HEAD, OPTIONS) läuft in einer Datenbank-Transaktion, und ihre Audit-Einträge
/// werden in derselben Transaktion geschrieben (Sicherheitsanalyse F-02): Gelingt das Protokollieren nicht, wird auch die
/// Änderung zurückgerollt, statt ohne Eintrag im Audit-Log bestehen zu bleiben.
/// - Erfolg und erwartete Fehler (<see cref="ApiException"/>, z. B. falsches Passwort): Audit-Einträge schreiben, dann
///   bestätigen. Änderungen vor einem erwarteten Fehler bleiben wie bisher erhalten (z. B. Zähler für Fehlversuche).
/// - Unerwartete Fehler: alles zurückrollen, gesammelte Audit-Einträge verwerfen (sie beschrieben nicht Geschehenes).
/// Die Audit-Einträge kommen erst unmittelbar vor dem Bestätigen in die Hash-Kette; deren Sperre wird also zuletzt
/// genommen und sofort wieder freigegeben, damit sich parallele Anfragen nicht gegenseitig blockieren.
/// </summary>
public sealed class RequestTransactionFilter(BastionDb db, AuditService audit, ILogger<RequestTransactionFilter> logger) : IAsyncActionFilter
{
    public async Task OnActionExecutionAsync(ActionExecutingContext ctx, ActionExecutionDelegate next)
    {
        var method = ctx.HttpContext.Request.Method;
        if (HttpMethods.IsGet(method) || HttpMethods.IsHead(method) || HttpMethods.IsOptions(method))
        {
            await next();
            return;
        }

        audit.DeferToRequestTransaction();
        await using var tx = await db.Database.BeginTransactionAsync();
        var executed = await next();
        var expected = executed.Exception is ApiException;
        if (executed.Exception is not null && !expected)
        {
            await tx.RollbackAsync();
            audit.DiscardDeferred();
            return;
        }
        try
        {
            await audit.FlushDeferred();
            await tx.CommitAsync();
            // Erst jetzt stehen die Einträge sicher in der Kette
            audit.DiscardDeferred();
        }
        catch (Exception e) when (expected)
        {
            // Die Transaktion ist schon abgebrochen (z. B. ein Datenbankfehler, der als erwarteter Fehler gemeldet wird):
            // zurückrollen und die Audit-Einträge (etwa über den Fehlversuch) eigenständig schreiben. Der ursprüngliche
            // Fehler geht wie gewohnt an den Client.
            logger.LogWarning(e, "Transaktion nach erwartetem Fehler nicht bestätigt; Audit-Einträge werden einzeln geschrieben");
            try
            {
                await tx.RollbackAsync();
            }
            catch (Exception rollbackError)
            {
                // Nach einem gescheiterten Commit ist die Transaktion womöglich schon beendet
                logger.LogDebug(rollbackError, "Rollback nach gescheitertem Commit");
            }
            await audit.FlushDeferredStandalone();
        }
    }
}
