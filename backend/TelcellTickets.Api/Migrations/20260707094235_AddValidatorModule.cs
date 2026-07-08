using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace TelcellTickets.Api.Migrations
{
    /// <inheritdoc />
    public partial class AddValidatorModule : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<Guid>(
                name: "ScannedByValidatorId",
                table: "Tickets",
                type: "uuid",
                nullable: true);

            migrationBuilder.CreateTable(
                name: "Validators",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uuid", nullable: false),
                    Email = table.Column<string>(type: "text", nullable: false),
                    PasswordHash = table.Column<string>(type: "text", nullable: false),
                    DisplayName = table.Column<string>(type: "text", nullable: false),
                    EventId = table.Column<Guid>(type: "uuid", nullable: false),
                    SessionToken = table.Column<string>(type: "text", nullable: true),
                    CreatedAt = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_Validators", x => x.Id);
                    table.ForeignKey(
                        name: "FK_Validators_Events_EventId",
                        column: x => x.EventId,
                        principalTable: "Events",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                });

            migrationBuilder.CreateIndex(
                name: "IX_Tickets_ScannedByValidatorId",
                table: "Tickets",
                column: "ScannedByValidatorId");

            migrationBuilder.CreateIndex(
                name: "IX_Validators_Email",
                table: "Validators",
                column: "Email");

            migrationBuilder.CreateIndex(
                name: "IX_Validators_EventId",
                table: "Validators",
                column: "EventId");

            migrationBuilder.AddForeignKey(
                name: "FK_Tickets_Validators_ScannedByValidatorId",
                table: "Tickets",
                column: "ScannedByValidatorId",
                principalTable: "Validators",
                principalColumn: "Id",
                onDelete: ReferentialAction.SetNull);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropForeignKey(
                name: "FK_Tickets_Validators_ScannedByValidatorId",
                table: "Tickets");

            migrationBuilder.DropTable(
                name: "Validators");

            migrationBuilder.DropIndex(
                name: "IX_Tickets_ScannedByValidatorId",
                table: "Tickets");

            migrationBuilder.DropColumn(
                name: "ScannedByValidatorId",
                table: "Tickets");
        }
    }
}
