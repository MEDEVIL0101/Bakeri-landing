import { useEffect, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { Button, Card, ConfirmModal, EmptyState, ErrorBanner, Input, PageHeader, Spinner, useLoad, useToast } from '../../components/ui';
import { deleteRecipe, getRecipe, recipeImageURL } from '../../lib/data';
import type { RecipeIngredient } from '../../lib/types';

function amount(n: number): string {
  return Number.isInteger(n) ? String(n) : n.toFixed(2).replace(/0+$/, '').replace(/\.$/, '');
}

function ingredientLine(i: RecipeIngredient, scale: number): string {
  const qty = i.volume_amount * scale;
  const unit = i.volume_unit === 'none' ? '' : ` ${i.volume_unit}`;
  const grams = i.grams_per_cup > 0 && i.volume_unit === 'cup' ? ` (${Math.round(qty * i.grams_per_cup)} g)` : '';
  return qty > 0 ? `${amount(qty)}${unit}${grams}` : '';
}

export function RecipeDetailPage() {
  const { id } = useParams();
  const navigate = useNavigate();
  const toast = useToast();
  const { data, loading, error, reload } = useLoad(() => getRecipe(id!), [id]);
  const [img, setImg] = useState<string | null>(null);
  const [batch, setBatch] = useState('1');
  const [deleting, setDeleting] = useState(false);

  useEffect(() => {
    if (data?.recipe) recipeImageURL(data.recipe).then(setImg);
  }, [data?.recipe]);

  if (loading) return <div className="page"><Spinner /></div>;
  if (error) return <div className="page"><ErrorBanner message={error} onRetry={reload} /></div>;
  if (!data) return <div className="page"><EmptyState title="Recipe not found" action={<Link to="/recipes">Back to recipes</Link>} /></div>;

  const { recipe, ingredients } = data;
  const scale = Math.max(0, Number(batch) || 0);

  return (
    <div className="page">
      <PageHeader
        back={<Link to="/recipes" className="back-link">← Recipes</Link>}
        title={recipe.name}
        subtitle={`Makes ${amount(recipe.yield_quantity * scale)} ${recipe.yield_unit}${recipe.prep_time_minutes ? ` · Prep ${recipe.prep_time_minutes} min` : ''}${recipe.bake_time_minutes ? ` · Bake ${recipe.bake_time_minutes} min` : ''}`}
        actions={<>
          <Button variant="ghost" onClick={() => setDeleting(true)}>Delete</Button>
          <Button variant="secondary" onClick={() => window.print()}>Print</Button>
          <Link to={`/recipes/${recipe.id}/edit`} className="btn btn-primary">Edit</Link>
        </>}
      />
      <div className="detail-grid">
        <div className="stack-lg">
          <Card title="Ingredients" actions={
            <label className="batch">Batch × <Input className="w-num" type="number" min="0.25" step="0.25" value={batch} onChange={(e) => setBatch(e.target.value)} /></label>
          }>
            {ingredients.length === 0 ? <p className="muted">No ingredients yet.</p> : (
              <table className="table">
                <tbody>
                  {ingredients.map((i) => (
                    <tr key={i.id}>
                      <td className="nowrap">{ingredientLine(i, scale)}</td>
                      <td>{i.name}{i.notes && <span className="small muted"> — {i.notes}</span>}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Card>
          {recipe.instructions && <Card title="Method"><p className="prewrap">{recipe.instructions}</p></Card>}
          {recipe.notes && <Card title="Notes"><p className="prewrap">{recipe.notes}</p></Card>}
        </div>
        <div className="stack-lg">
          {img && <Card><img src={img} alt="" className="recipe-img" /></Card>}
          {recipe.tags.length > 0 && <Card title="Tags"><div className="chips">{recipe.tags.map((t) => <span key={t} className="chip">{t}</span>)}</div></Card>}
        </div>
      </div>
      {deleting && (
        <ConfirmModal title={`Delete “${recipe.name}”?`} body="It’s removed from Bakeri on all your devices." confirmLabel="Delete recipe" danger
          onClose={() => setDeleting(false)}
          onConfirm={async () => { await deleteRecipe(recipe); toast('Recipe deleted'); navigate('/recipes'); }} />
      )}
    </div>
  );
}
