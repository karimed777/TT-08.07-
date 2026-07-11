using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace TelcellTickets.Api.Migrations
{
    /// <inheritdoc />
    public partial class AddScanConflicts : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "ScanConflicts",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    TicketId = table.Column<Guid>(type: "uuid", nullable: false),
                    EventId = table.Column<Guid>(type: "uuid", nullable: false),
                    WinnerValidatorId = table.Column<Guid>(type: "uuid", nullable: false),
                    WinnerScannedAt = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    LoserValidatorId = table.Column<Guid>(type: "uuid", nullable: false),
                    LoserScannedAt = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    CreatedAt = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    Resolved = table.Column<bool>(type: "boolean", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_ScanConflicts", x => x.Id);
                    table.ForeignKey(
                        name: "FK_ScanConflicts_Tickets_TicketId",
                        column: x => x.TicketId,
                        principalTable: "Tickets",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_ScanConflicts_EventId",
                table: "ScanConflicts",
                column: "EventId");

            migrationBuilder.CreateIndex(
                name: "IX_ScanConflicts_Resolved",
                table: "ScanConflicts",
                column: "Resolved");

            migrationBuilder.CreateIndex(
                name: "IX_ScanConflicts_TicketId",
                table: "ScanConflicts",
                column: "TicketId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "ScanConflicts");
        }
    }
}
