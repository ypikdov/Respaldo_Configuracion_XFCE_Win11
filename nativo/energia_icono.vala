namespace Win11 {

internal void dibujar_energia (Cairo.Context cr, string icono) {
    const double RAD = Math.PI / 180;
    cr.set_line_width (1.2);
    cr.set_line_cap (Cairo.LineCap.ROUND);
    cr.set_line_join (Cairo.LineJoin.ROUND);
    switch (icono) {
        case "bloquear":
            cr.rectangle (3, 7, 10, 7.4);
            cr.move_to (5, 7);
            cr.line_to (5, 4.6);
            cr.arc (8, 4.6, 3, Math.PI, 0);
            cr.line_to (11, 7);
            cr.stroke ();
            cr.arc (8, 10.7, 1, 0, 2 * Math.PI);
            cr.fill ();
            break;
        case "suspender":
            cr.arc (7.6, 8.4, 5.8, 20 * RAD, 265 * RAD);
            cr.curve_to (5.2, 6.6, 8.6, 11.4, 13.05, 10.4);
            cr.stroke ();
            break;
        case "salir":
            cr.move_to (8, 2.4);
            cr.line_to (2.8, 2.4);
            cr.line_to (2.8, 13.6);
            cr.line_to (8, 13.6);
            cr.move_to (6.4, 8);
            cr.line_to (14, 8);
            cr.move_to (11, 5);
            cr.line_to (14, 8);
            cr.line_to (11, 11);
            cr.stroke ();
            break;
        case "reiniciar":
            cr.arc (8, 8.2, 5.6, -30 * RAD, 285 * RAD);
            cr.stroke ();
            cr.move_to (13.2, 2);
            cr.line_to (13.2, 5.4);
            cr.line_to (9.8, 5.4);
            cr.stroke ();
            break;
        case "apagar":
            cr.arc (8, 8.6, 5.6, -55 * RAD, 235 * RAD);
            cr.move_to (8, 1.8);
            cr.line_to (8, 7.6);
            cr.stroke ();
            break;
    }
}

}
