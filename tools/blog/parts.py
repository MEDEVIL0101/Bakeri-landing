"""Small HTML helpers shared by the blog articles."""
YES = '<span class="y">Yes</span>'
NO = '<span class="n">No</span>'

def T(caption, head, rows):
    h = ''.join('<th scope="col">%s</th>' % (c or '<span class="vh">Feature</span>') for c in head)
    b = ''.join('<tr><th scope="row">%s</th>%s</tr>' % (r[0], ''.join('<td>%s</td>' % c for c in r[1:])) for r in rows)
    wide = (' wide' if len(head) > 4 else '') + (' hl2' if head[1] == 'Bakerï' else ' hl4' if head[-1] == 'Bakerï Creator Pro' else '')
    return ('\n<div class="tbl%s" role="region" tabindex="0" aria-label="%s"><table><caption class="vh">%s</caption>'
            '<thead><tr>%s</tr></thead><tbody>%s</tbody></table></div>\n') % (wide, caption, caption, h, b)
